#!/bin/zsh
source ${0:A:h}/lib.sh
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
tmp=$(mk_tmp)
export FAKE_ARGS_LOG=$tmp/args
# fake worker work: create and commit a.txt in its cwd
cat > $tmp/plan <<'EOF'
print a > a.txt && git add a.txt && git -c user.name=w -c user.email=w@w commit -qm "feat: a"
FAKE_RESULT=$'STATUS: done\nSUMMARY: made a\nDECISIONS:\nTEST: true -> exit 0\nCOMMIT: x\n---\ndetail'
EOF
export FAKE_PLAN=$tmp/plan

osj=$(rex new orchtest-orch --json --cwd /tmp)
export ORCH_SESSION=$(print -r -- $osj | jq -r .session_id)
export REX_BLOCK=$(print -r -- $osj | jq -r '.initial_windows[0].block_ids[0]')
nsess() { rex ls --json | jq '[.sessions[] | select(.label|startswith("orchtest"))] | length'; }
nwin() { rex window ls -s $ORCH_SESSION --json | jq '.windows | length'; }
repo=$(cd $(mk_repo) && pwd -P)
run=$(orch-run-new $repo "orchtest worker")
sid=$(orch_env_get $run SESSION); slug=$(orch_env_get $run SLUG)
print "OWNS: a.txt" > $run/brief-A.md
print "OWNS: -" > $run/brief-B.md

ns0=$(nsess); nw0=$(nwin)
orch-worker-start $run A schema 1 1 1 1 >/dev/null; assert_eq 0 $? "start A"
win=$(orch_env_get $run WINDOW)
assert_contains "$win" "window:" "WINDOW recorded"
assert_eq $((nw0+1)) "$(nwin)" "first worker makes one tab"
assert_eq $slug "$(rex window ls -s $sid --json | jq -r --arg w $win '.windows[] | select(.window_id==$w) | .label')" "tab named by slug"
row=$(awk -F'\t' '$1=="A"' $run/workers.tsv)
assert_eq $'sonnet\tlow\tauto\t30\t2' "$(print -r -- $row | cut -f4-8)" "A score row"
assert_eq "${run:A}/wt-A" "$(print -r -- $row | cut -f9)" "A cwd = worktree"
blockA=$(print -r -- $row | cut -f2)
assert_contains "$blockA" "block:" "A block recorded"
assert_eq A-schema "$(rex block ls -s $sid --json | jq -r --arg b $blockA '.. | objects | select(.block_id? == $b) | .label' | head -1)" "pane label"

wait_for $run/events.tsv $'A\tfinished' 15; assert_eq 0 $? "A finished event"
assert_contains "$(cat $run/events.tsv)" $'A\tstarted\t1' "started event"
assert_contains "$(cat $run/events.tsv)" $'A\tfinished\t1\tsuccess\texit=0\tdenials=0' "finished event"
assert_eq "STATUS: done" "$(head -1 $run/result-A.md)" "result file"
assert_eq $'A\t1\tsonnet\tlow\tsuccess\t0\t3\t1234\t0.01\t10\t20\t300\t400' "$(awk -F'\t' '$1=="A"' $run/metrics.tsv | cut -f1-13)" "metrics row"
[[ -s $run/A.1.jsonl ]]; assert_eq 0 $? "jsonl kept"
args=$(grep -- "-p" $FAKE_ARGS_LOG | head -1)
assert_contains "$args" $'--max-turns\t30' "max-turns passed"
assert_contains "$args" $'--max-budget-usd\t2' "budget passed"
assert_contains "$args" $'--permission-prompts\tnone' "prompts none"
assert_contains "$args" $'--permission-mode\tauto' "perm auto"
assert_not_contains "$args" "--worktree" "no --worktree"
assert_eq orch/$slug/A "$(git -C $run/wt-A branch --show-current)" "A branch"
assert_eq "feat: a" "$(git -C $run/wt-A log -1 --format=%s)" "A commit in worktree"
assert_contains "$(cat $run/log.md)" "1/1/1/1" "score logged"

orch-worker-start $run B read 0 0 0 0 >/dev/null; assert_eq 0 $? "start B"
assert_eq $((nw0+1)) "$(nwin)" "B shares the tab"
assert_eq $ns0 "$(nsess)" "no new session"
assert_eq 2 "$(rex block ls -s $sid --json | jq --arg w $win '[.blocks[] | select(.window_id==$w)] | length')" "2 panes for A,B"
assert_eq "-" "$(orch_worker_field $run B 10)" "B no worktree"
assert_eq "$repo" "$(orch_worker_field $run B 9)" "B cwd = project"
[[ ! -e $run/wt-B ]]; assert_eq 0 $? "no wt-B"

orch-worker-start $run C x 0 0 0 2 >/dev/null 2>&1; assert_eq 1 $? "no brief -> 1"
print "OWNS: c" > $run/brief-C.md
FAKE_PLAN= orch-worker-start $run C x 0 0 0 2 >/dev/null; assert_eq manual "$(orch_worker_field $run C 6)" "C manual"
orch-worker-start $run C x 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "duplicate W -> 1"
wait_for $run/events.tsv $'C\tfinished' 15
assert_eq 3 "$(rex block ls -s $sid --json | jq --arg w $win '[.blocks[] | select(.window_id==$w)] | length')" "3 panes for A,B,C"
assert_eq $((nw0+1)) "$(nwin)" "still one tab"
assert_eq $ns0 "$(nsess)" "still no new session"

# tab closed by the user -> next worker makes a fresh tab, WINDOW updated
run2=$(orch-run-new $repo "orchtest dead anchor")
slug2=$(orch_env_get $run2 SLUG)
print "OWNS: a.txt" > $run2/brief-A.md; print "OWNS: -" > $run2/brief-B.md
orch-worker-start $run2 A schema 1 1 1 1 >/dev/null 2>&1; assert_eq 0 $? "start A (run2)"
w1=$(orch_env_get $run2 WINDOW)
wait_for $run2/events.tsv $'A\tfinished' 15
rex window close -s $sid $w1 >/dev/null 2>&1
orch-worker-start $run2 B read 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "tab closed -> start ok"
w2=$(orch_env_get $run2 WINDOW)
assert_contains "$w2" "window:" "WINDOW replaced"
[[ $w2 != $w1 ]]; assert_eq 0 $? "WINDOW is a new tab"
assert_eq $slug2 "$(rex window ls -s $sid --json | jq -r --arg w $w2 '.windows[] | select(.window_id==$w) | .label')" "new tab named by slug"
assert_contains "$(orch_worker_field $run2 B 2)" "block:" "B block recorded (new tab)"

# rex run fails -> only this call's leftovers removed, retry works
run3=$(orch-run-new $repo "orchtest rollback")
slug3=$(orch_env_get $run3 SLUG)
print "OWNS: a.txt" > $run3/brief-A.md; print "OWNS: -" > $run3/brief-B.md
realrex=$(command -v rex); shim=$(mk_tmp)
print -r -- '#!/bin/sh
[ "$1" = run ] && [ -n "$FAIL_RUN" ] && exit 1
exec "'${realrex}'" "$@"' > $shim/rex; chmod +x $shim/rex
nw=$(nwin)
FAIL_RUN=1 PATH=$shim:$PATH orch-worker-start $run3 A schema 1 1 1 1 >/dev/null 2>&1; assert_eq 1 $? "rex run fails -> 1"
[[ ! -e $run3/wt-A ]]; assert_eq 0 $? "wt-A removed"
git -C $repo show-ref --quiet refs/heads/orch/$slug3/A; assert_eq 1 $? "branch removed"
assert_eq "" "$(cat $run3/workers.tsv)" "workers.tsv row removed"
assert_eq $nw "$(nwin)" "no tab left behind"
FAIL_RUN=1 PATH=$shim:$PATH orch-worker-start $run3 B read 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "read-only rex run fails -> 1"
[[ ! -e $run3/B.pre ]]; assert_eq 0 $? "B.pre removed"
assert_eq "" "$(cat $run3/workers.tsv)" "workers.tsv empty after B"
orch-worker-start $run3 A schema 1 1 1 1 >/dev/null 2>&1; assert_eq 0 $? "retry A ok"
wait_for $run3/events.tsv $'A\tfinished' 15
assert_eq $ns0 "$(nsess)" "no new session at the end"
# --- a4 hardening
rex2=$(mk_tmp)
print -r -- '#!/bin/sh
case "$1 $2" in
  "run -s"|"run -b")
    case "$FAKE_RUN" in
      empty) exit 0 ;;                                  # exit 0, no JSON
      garbage) echo "not json"; exit 0 ;;
      createfail) "'${realrex}'" "$@"; exit 1 ;;            # pane made, then error
      lockfail) [ -n "$LOCK_WT" ] && git -C "$LOCK_REPO" worktree lock "$LOCK_WT"; exit 1 ;;
    esac ;;
  "block ls") [ -n "$FAKE_LS_FAIL" ] && exit 1; [ -n "$FAKE_LS_JUNK" ] && { echo "oops"; exit 0; } ;;
esac
exec "'${realrex}'" "$@"' > $rex2/rex; chmod +x $rex2/rex
npanes() { rex block ls -s $ORCH_SESSION --json | jq '.blocks | length'; }

run4=$(orch-run-new $repo "orchtest harden"); slug4=$(orch_env_get $run4 SLUG)
print "OWNS: a.txt" > $run4/brief-A.md; print "OWNS: -" > $run4/brief-B.md; print "OWNS: -" > $run4/brief-C.md
np=$(npanes); nw=$(nwin)
for mode in empty garbage; do
  FAKE_RUN=$mode PATH=$rex2:$PATH orch-worker-start $run4 A x 1 1 1 1 >/dev/null 2>&1; assert_eq 1 $? "rex run $mode -> 1"
  assert_eq "" "$(cat $run4/workers.tsv)" "$mode: no row left"
  [[ ! -e $run4/wt-A ]]; assert_eq 0 $? "$mode: wt-A removed"
done
assert_eq $np "$(npanes)" "no pane created"
FAKE_RUN=createfail PATH=$rex2:$PATH orch-worker-start $run4 A x 1 1 1 1 >/dev/null 2>&1; assert_eq 1 $? "rex run created pane then failed -> 1"
assert_eq $np "$(npanes)" "orphan pane closed"
assert_eq $nw "$(nwin)" "orphan tab closed"
[[ ! -e $run4/wt-A ]]; assert_eq 0 $? "createfail: wt-A removed"

# rollback failing to remove the worktree says so on stderr
err=$(LOCK_REPO=$repo LOCK_WT=$run4/wt-A FAKE_RUN=lockfail PATH=$rex2:$PATH orch-worker-start $run4 A x 1 1 1 1 2>&1 >/dev/null)
assert_contains "$err" "warning: git worktree remove" "worktree remove failure is reported"
git -C $repo worktree unlock $run4/wt-A 2>/dev/null; git -C $repo worktree remove --force $run4/wt-A 2>/dev/null
git -C $repo branch -D orch/$slug4/A >/dev/null 2>&1

# rex block ls fails / junk -> stop, open nothing
orch-worker-start $run4 A x 1 1 1 1 >/dev/null 2>&1; assert_eq 0 $? "start A (run4)"
np=$(npanes)
for v in FAKE_LS_FAIL FAKE_LS_JUNK; do
  env $v=1 PATH=$rex2:$PATH $BIN/orch-worker-start $run4 B read 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "$v -> 1"
  assert_eq $np "$(npanes)" "$v: no pane opened"
  assert_eq 1 "$(wc -l < $run4/workers.tsv | tr -d ' ')" "$v: workers.tsv untouched"
done

# rollback removes only W's row when others exist
FAKE_RUN=empty PATH=$rex2:$PATH orch-worker-start $run4 B read 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "B rex run empty -> 1"
assert_eq "A" "$(cut -f1 $run4/workers.tsv)" "only A's row remains"
assert_contains "$(orch_worker_field $run4 A 2)" "block:" "A's block still recorded"
wait_for $run4/events.tsv $'A\tfinished' 15
assert_eq $ns0 "$(nsess)" "no new session (a4)"
# --- a2: orchestrator dragged to another session -> the tab follows on the next worker; ORCH_SESSION that lies -> refuse
osjB=$(rex new orchtest-orchB --json --cwd /tmp); sB=$(print -r -- $osjB | jq -r .session_id)
run5=$(orch-run-new $repo "orchtest drag"); slug5=$(orch_env_get $run5 SLUG)
print "OWNS: a.txt" > $run5/brief-A.md; print "OWNS: -" > $run5/brief-B.md; print "OWNS: -" > $run5/brief-C.md
orch-worker-start $run5 A x 1 1 1 1 >/dev/null 2>&1; assert_eq 0 $? "start A (run5)"
w5=$(orch_env_get $run5 WINDOW)
winlabel() { rex window ls -s $1 --json | jq -r --arg w $w5 '.windows[] | select(.window_id==$w) | .label'; }
assert_eq $slug5 "$(winlabel $ORCH_SESSION)" "tab starts in session A"
wait_for $run5/events.tsv $'A\tfinished' 15
sA=$ORCH_SESSION
ownw=$(rex block ls -s $sA --json | jq -r --arg b $REX_BLOCK '.blocks[] | select(.block_id==$b) | .window_id')
rex window move -s $ORCH_SESSION $ownw --to $sB >/dev/null 2>&1; assert_eq 0 $? "drag orchestrator window to B"
err=$(orch-worker-start $run5 B read 0 0 0 0 2>&1 >/dev/null); assert_eq 1 $? "stale ORCH_SESSION -> 1"
assert_contains "$err" "refusing to pick one" "stale ORCH_SESSION named"
assert_eq "$slug5" "$(winlabel $ORCH_SESSION)" "tab did not move on refusal"
export ORCH_SESSION=$sB   # what a stale/hand-set value must be changed to
orch-worker-start $run5 B read 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "start B after drag"
assert_eq $slug5 "$(winlabel $sB)" "tab now in session B"
assert_eq "" "$(winlabel $sA)" "tab gone from session A"
assert_eq $sB "$(orch_env_get $run5 SESSION)" "run.env SESSION updated"
assert_eq 2 "$(rex block ls -s $sB --json | jq --arg w $w5 '[.blocks[] | select(.window_id==$w)] | length')" "both panes in the moved tab"
wait_for $run5/events.tsv $'A\tfinished' 15
# unset ORCH_SESSION: the block alone decides, and drag back works too
unset ORCH_SESSION
rex window move -s $sB $ownw --to $sA >/dev/null 2>&1
orch-worker-start $run5 C x 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "start C after dragging back"
assert_eq $slug5 "$(winlabel $sA)" "tab followed back to A"
export ORCH_SESSION=$sA

# --- a4: two starts at once on one run -> 2 rows, one tab, 2 panes, no lock left
run6=$(orch-run-new $repo "orchtest parallel"); slug6=$(orch_env_get $run6 SLUG)
print "OWNS: -" > $run6/brief-A.md; print "OWNS: -" > $run6/brief-B.md
nw=$(nwin)
$BIN/orch-worker-start $run6 A r 0 0 0 0 >/dev/null 2>&1 &
pa=$!
$BIN/orch-worker-start $run6 B r 0 0 0 0 >/dev/null 2>&1 &
pb=$!
wait $pa; assert_eq 0 $? "parallel start A"; wait $pb; assert_eq 0 $? "parallel start B"
assert_eq 2 "$(wc -l < $run6/workers.tsv | tr -d ' ')" "parallel: 2 workers.tsv rows"
assert_eq 2 "$(cut -f2 $run6/workers.tsv | grep -c '^block:')" "parallel: both rows have a block"
assert_eq $((nw+1)) "$(nwin)" "parallel: one tab"
w6=$(orch_env_get $run6 WINDOW)
assert_eq 2 "$(rex block ls -s $ORCH_SESSION --json | jq --arg w $w6 '[.blocks[] | select(.window_id==$w)] | length')" "parallel: 2 panes"
assert_eq 1 "$(grep -c '^WINDOW=' $run6/run.env)" "parallel: one WINDOW line"
[[ ! -e $run6/.lock ]]; assert_eq 0 $? "lock removed"
# lock held by a live process -> bounded wait is not tested; a stale lock (dead pid) is taken over
mkdir $run6/.lock; print 999999 > $run6/.lock/pid; print "OWNS: -" > $run6/brief-C.md
orch-worker-start $run6 C r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "stale lock taken over"
[[ ! -e $run6/.lock ]]; assert_eq 0 $? "lock removed after stale takeover"
# --- c2: --group = one tab per group, panes inside; no --group = slug tab; no new session
run7=$(orch-run-new $repo "orchtest groups"); slug7=$(orch_env_get $run7 SLUG)
for w in A B C D; do print "OWNS: -" > $run7/brief-$w.md; done
nw=$(nwin); ns=$(nsess)
orch-worker-start --group "việc A" $run7 A r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "group A1"
orch-worker-start --group "việc B" $run7 B r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "group B1"
orch-worker-start --group "việc A" $run7 C r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "group A2"
orch-worker-start $run7 D r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "default group"
wa=$(orch_env_get $run7 WINDOW.viec-a); wb=$(orch_env_get $run7 WINDOW.viec-b); wd=$(orch_env_get $run7 WINDOW)
assert_eq $((nw+3)) "$(nwin)" "3 groups -> 3 tabs"
assert_eq 2 "$(rex block ls -s $ORCH_SESSION --json | jq --arg w $wa '[.blocks[] | select(.window_id==$w)] | length')" "group A tab: 2 panes"
assert_eq 1 "$(rex block ls -s $ORCH_SESSION --json | jq --arg w $wb '[.blocks[] | select(.window_id==$w)] | length')" "group B tab: 1 pane"
assert_eq 1 "$(rex block ls -s $ORCH_SESSION --json | jq --arg w $wd '[.blocks[] | select(.window_id==$w)] | length')" "default tab: 1 pane"
assert_eq "việc A" "$(rex window ls -s $ORCH_SESSION --json | jq -r --arg w $wa '.windows[] | select(.window_id==$w) | .label')" "tab named by group"
assert_eq $slug7 "$(rex window ls -s $ORCH_SESSION --json | jq -r --arg w $wd '.windows[] | select(.window_id==$w) | .label')" "default tab named by slug"
assert_eq $ns "$(nsess)" "groups: no new session"
orch-worker-start --group $run7 E r 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "--group without a name -> 1"
# all tabs of the run follow a dragged orchestrator
sB7=$(rex new orchtest-orchG --json --cwd /tmp | jq -r .session_id); sA7=$ORCH_SESSION
ow=$(rex block ls -s $sA7 --json | jq -r --arg b $REX_BLOCK '.blocks[] | select(.block_id==$b) | .window_id')
rex window move -s $sA7 $ow --to $sB7 >/dev/null 2>&1; export ORCH_SESSION=$sB7
$BIN/orch-sync-tab $run7 >/dev/null; assert_eq 0 $? "sync after drag"
assert_eq 3 "$(rex window ls -s $sB7 --json | jq --arg a $wa --arg b $wb --arg d $wd '[.windows[] | select(.window_id==$a or .window_id==$b or .window_id==$d)] | length')" "all 3 tabs moved to B"
# cleanup closes every tab of an old run
ago=$(date -v-10d +%Y%m%d%H%M); find $run7 -exec touch -h -t $ago {} + 2>/dev/null
for r in $ORCH_RUNS/*(N/); do [[ $r != $run7 ]] && find $r -exec touch -h -t $(date +%Y%m%d%H%M) {} + 2>/dev/null; done
rm -f $ORCH_RUNS/CURRENT.*
orch-cleanup >/dev/null
assert_eq 0 "$(rex window ls -s $sB7 --json | jq --arg a $wa --arg b $wb --arg d $wd '[.windows[] | select(.window_id==$a or .window_id==$b or .window_id==$d)] | length')" "cleanup closed every tab of the run"
finish
