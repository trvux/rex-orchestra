#!/bin/zsh
source ${0:A:h}/lib.sh
tmp_err=$(mk_tmp)/err
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
osj=$(rex new orchtest-orch --json --cwd /tmp)
export ORCH_SESSION=$(print -r -- $osj | jq -r .session_id)
export REX_BLOCK=$(print -r -- $osj | jq -r '.initial_windows[0].block_ids[0]')
nwin() { rex window ls -s $ORCH_SESSION --json | jq '.windows | length'; }
repo=$(mk_repo)
old=$(orch-run-new $repo "orchtest old run")
keep=$(orch-run-new $repo "orchtest keepme"); mv $keep ${keep:h}/keep-old; keep=${keep:h}/keep-old
new=$(orch-run-new $repo "orchtest new run")
print "OWNS: a" > $old/brief-A.md
orch-worker-start $old A r 0 0 0 1 >/dev/null
wait_for $old/events.tsv $'^A\tfinished' 15
oldwin=$(orch_env_get $old WINDOW)
assert_contains "$oldwin" "window:" "old run has a tab"
nw=$(nwin)
ago=$(date -v-10d +%Y%m%d%H%M)
find $old $keep -exec touch -h -t $ago {} + 2>/dev/null

out=$(orch-cleanup)
assert_eq $'REMOVED\t'"$old" "$out" "only old run removed"
[[ ! -e $old && -e $keep && -e $new ]]; assert_eq 0 $? "dirs"
assert_not_contains "$(git -C $repo worktree list)" "${old:t}" "old worktrees pruned"
assert_contains "$(git -C $repo branch --list 'orch/*')" "orchtest-old-run/A" "branches kept"
assert_eq $((nw-1)) "$(nwin)" "old run's tab closed"
assert_eq "" "$(rex window ls -s $ORCH_SESSION --json | jq -r --arg w $oldwin '.windows[] | select(.window_id==$w) | .label')" "that tab is gone"
assert_eq 1 "$(rex ls --json | jq --arg s $ORCH_SESSION '[.sessions[] | select(.session_id==$s)] | length')" "orchestrator session NOT killed"
assert_eq 1 "$(rex block ls -s $ORCH_SESSION --json | jq --arg b $REX_BLOCK '[.blocks[] | select(.block_id==$b)] | length')" "orchestrator pane alive"

# legacy run (SHELL_BLOCK, own job session) -> session still killed
jsj=$(rex new orchtest-legacy --json --cwd /tmp); jsid=$(print -r -- $jsj | jq -r .session_id)
leg=$ORCH_RUNS/repo-legacy; mkdir -p $leg
print -r -- "SESSION=$jsid"$'\nSHELL_BLOCK=block:x\nPROJECT='$repo > $leg/run.env
find $leg -exec touch -h -t $ago {} + 2>/dev/null
out=$(orch-cleanup)
assert_eq $'REMOVED\t'"$leg" "$out" "legacy run removed"
assert_eq 0 "$(rex ls --json | jq --arg s $jsid '[.sessions[] | select(.session_id==$s)] | length')" "legacy job session killed"
assert_eq 1 "$(rex ls --json | jq --arg s $ORCH_SESSION '[.sessions[] | select(.session_id==$s)] | length')" "orchestrator session still alive"
# a run pointed to by ANY CURRENT.* is not removed, even when old
osj2=$(rex new orchtest-orch2 --json --cwd /tmp); sidB=$(print -r -- $osj2 | jq -r .session_id)
rA=$(orch-run-new $repo "orchtest cur a")
BLKB=$(print -r -- $osj2 | jq -r '.initial_windows[0].block_ids[0]')
rB=$(ORCH_SESSION=$sidB REX_BLOCK=$BLKB $BIN/orch-run-new $repo "orchtest cur b")
rC=$(orch-run-new $repo "orchtest cur c")   # replaces rA as the pointer of session 1
find $rA $rB $rC -exec touch -h -t $ago {} + 2>/dev/null
out=$(orch-cleanup)
assert_eq $'REMOVED\t'"$rA" "$out" "only the run no pointer refers to is removed"
[[ -e $rB && -e $rC ]]; assert_eq 0 $? "pointed runs of both sessions kept"
# a3: the legacy single CURRENT file also protects a run
rL=$(orch-run-new $repo "orchtest legacy ptr"); print -r -- $rL > $ORCH_RUNS/CURRENT
rN=$(orch-run-new $repo "orchtest no pointer")      # replaces rL as this orchestrator's block pointer; rL stays protected by CURRENT only
rM=$(ORCH_SESSION=$sidB REX_BLOCK=$BLKB $BIN/orch-run-new $repo "orchtest pointer b2")   # B's pointer
rK=$(orch-run-new $repo "orchtest newest")           # replaces rN
assert_eq "$rK" "$(cat $ORCH_RUNS/CURRENT.${REX_BLOCK#block:})" "pointer is keyed by orchestrator block"
find $rL $rN $rM $rK -exec touch -h -t $ago {} + 2>/dev/null
# a5: rN has ORCH_BLOCK and no WINDOW (no worker ever started): removed, no session killed, no error
nsb=$(rex ls --json | jq '[.sessions[] | select(.label|startswith("orchtest"))] | length')
assert_eq "" "$(orch_env_get $rN WINDOW)" "rN has no WINDOW"
out=$(orch-cleanup 2>$tmp_err); code=$?
assert_eq 0 $code "no-WINDOW run: exit 0"
assert_eq "" "$(cat $tmp_err)" "no-WINDOW run: no error output"
assert_contains "$out" $'REMOVED\t'"$rN" "the unprotected no-WINDOW run is removed"
assert_not_contains "$out" "$rL" "rL not removed while CURRENT names it"
[[ -e $rL && -e $rM && -e $rK ]]; assert_eq 0 $? "legacy CURRENT and block pointers protect their runs"
assert_eq $nsb "$(rex ls --json | jq '[.sessions[] | select(.label|startswith("orchtest"))] | length')" "no session killed"
rm -f $ORCH_RUNS/CURRENT
out=$(orch-cleanup)
assert_eq $'REMOVED\t'"$rL" "$out" "without the legacy file rL is removed"
# d3: close a tab only while rex shows that id AND the label we gave it
mk_old_run() { # name -> run with one read-only worker started (so it has a tab), aged 10 days
  local r; r=$(orch-run-new $repo "orchtest $1"); print "OWNS: -" > $r/brief-A.md
  orch-worker-start $r A r 0 0 0 0 >/dev/null 2>&1
  print -r -- $r
}
rGone=$(mk_old_run tabgone); rRen=$(mk_old_run tabrenamed); rOk=$(mk_old_run tabok)
wGone=$(orch_env_get $rGone WINDOW); wRen=$(orch_env_get $rRen WINDOW); wOk=$(orch_env_get $rOk WINDOW)
wait_for $rGone/events.tsv $'A\tfinished' 15; wait_for $rRen/events.tsv $'A\tfinished' 15; wait_for $rOk/events.tsv $'A\tfinished' 15
sNow=$(orch_env_get $rOk SESSION)
rex window close -s $sNow $wGone >/dev/null 2>&1                    # the user already closed this tab
rex window rename -s $sNow $wRen "việc của tôi" >/dev/null 2>&1      # the user renamed this one
nwBefore=$(rex window ls -s $sNow --json | jq '.windows | length')
find $rGone $rRen $rOk -exec touch -h -t $ago {} + 2>/dev/null
rm -f $ORCH_RUNS/CURRENT.*
err=$(orch-cleanup 2>&1 >/dev/null)
[[ ! -e $rGone && ! -e $rRen && ! -e $rOk ]]; assert_eq 0 $? "all three run dirs removed"
assert_contains "$err" "not closing $wGone" "closed tab: one warning"
assert_contains "$err" "not found" "closed tab: says not found"
assert_contains "$err" "not closing $wRen" "renamed tab: one warning"
assert_contains "$err" "việc của tôi" "renamed tab: names the label"
assert_not_contains "$err" "not closing $wOk" "matching tab: closed silently"
assert_eq "việc của tôi" "$(rex window ls -s $sNow --json | jq -r --arg w $wRen '.windows[] | select(.window_id==$w) | .label')" "renamed tab NOT closed"
assert_eq "" "$(rex window ls -s $sNow --json | jq -r --arg w $wOk '.windows[]? | select(.window_id==$w) | .label')" "matching tab closed"
assert_eq $((nwBefore-1)) "$(rex window ls -s $sNow --json | jq '.windows | length')" "exactly one tab closed"
# group tabs: label is the group name recorded at creation
rGrp=$(orch-run-new $repo "orchtest grp"); print "OWNS: -" > $rGrp/brief-A.md
orch-worker-start --group "việc X" $rGrp A r 0 0 0 0 >/dev/null 2>&1
assert_eq "việc X" "$(orch_env_get $rGrp GROUPNAME.viec-x)" "group label recorded"
wG=$(orch_env_get $rGrp WINDOW.viec-x)
wait_for $rGrp/events.tsv $'A\tfinished' 15
find $rGrp -exec touch -h -t $ago {} + 2>/dev/null; rm -f $ORCH_RUNS/CURRENT.*
orch-cleanup >/dev/null 2>&1
assert_eq "" "$(rex window ls -s $sNow --json | jq -r --arg w $wG '.windows[]? | select(.window_id==$w) | .label')" "group tab closed when label matches"
# every orchtest session this test made (orch, orch2, legacy) is killed now
rex_kill_orchtest
assert_eq 0 "$(rex ls --json | jq '[.sessions[] | select(.label|startswith("orchtest"))] | length')" "no orchtest session left"
finish
