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

osj=$(rex new $T_PREFIX-orch --json --cwd /tmp)
export ORCH_SESSION=$(print -r -- $osj | jq -r .session_id)
export REX_BLOCK=$(print -r -- $osj | jq -r '.initial_windows[0].block_ids[0]')
nwin() { rex window ls -s $ORCH_SESSION --json | jq '.windows | length'; }
repo=$(cd $(mk_repo) && pwd -P)
run=$(orch-run-new $repo "orchtest worker")
sid=$(orch_env_get $run SESSION); slug=$(orch_env_get $run SLUG)
print "OWNS: a.txt" > $run/brief-A.md
print "OWNS: -" > $run/brief-B.md

ns0=$(nsess_own); nw0=$(nwin)
orch-worker-start $run A schema 1 1 1 1 >/dev/null; assert_eq 0 $? "start A"
win=$(orch_env_get $run WINDOW)
assert_contains "$win" "window:" "WINDOW recorded"
assert_soon $((nw0+1)) "first worker makes one tab" nwin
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
assert_soon $((nw0+1)) "B shares the tab" nwin
assert_eq $ns0 "$(nsess_own)" "no new session"
assert_soon 2 "2 panes for A,B" nblocks_in $sid $win
assert_eq "-" "$(orch_worker_field $run B 10)" "B no worktree"
assert_eq "$repo" "$(orch_worker_field $run B 9)" "B cwd = project"
[[ ! -e $run/wt-B ]]; assert_eq 0 $? "no wt-B"

orch-worker-start $run C x 0 0 0 2 >/dev/null 2>&1; assert_eq 1 $? "no brief -> 1"
print "OWNS: c" > $run/brief-C.md
FAKE_PLAN= orch-worker-start $run C x 0 0 0 2 >/dev/null; assert_eq manual "$(orch_worker_field $run C 6)" "C manual"
orch-worker-start $run C x 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "duplicate W -> 1"
wait_for $run/events.tsv $'C\tfinished' 15
assert_soon 3 "3 panes for A,B,C" nblocks_in $sid $win
assert_soon $((nw0+1)) "still one tab" nwin
assert_eq $ns0 "$(nsess_own)" "still no new session"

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
assert_soon $nw "no tab left behind" nwin
FAIL_RUN=1 PATH=$shim:$PATH orch-worker-start $run3 B read 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "read-only rex run fails -> 1"
[[ ! -e $run3/B.pre ]]; assert_eq 0 $? "B.pre removed"
assert_eq "" "$(cat $run3/workers.tsv)" "workers.tsv empty after B"
orch-worker-start $run3 A schema 1 1 1 1 >/dev/null 2>&1; assert_eq 0 $? "retry A ok"
wait_for $run3/events.tsv $'A\tfinished' 15
assert_eq $ns0 "$(nsess_own)" "no new session at the end"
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
assert_soon $nw "orphan tab closed" nwin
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
assert_eq $ns0 "$(nsess_own)" "no new session (a4)"
# --- a2: orchestrator dragged to another session -> the tab follows on the next worker; ORCH_SESSION that lies -> refuse
osjB=$(rex new $T_PREFIX-orchB --json --cwd /tmp); sB=$(print -r -- $osjB | jq -r .session_id)
run5=$(orch-run-new $repo "orchtest drag"); slug5=$(orch_env_get $run5 SLUG)
print "OWNS: a.txt" > $run5/brief-A.md; print "OWNS: -" > $run5/brief-B.md; print "OWNS: -" > $run5/brief-C.md
orch-worker-start $run5 A x 1 1 1 1 >/dev/null 2>&1; assert_eq 0 $? "start A (run5)"
w5=$(orch_env_get $run5 WINDOW)
winlabel() { rex window ls -s $1 --json | jq -r --arg w $w5 '.windows[] | select(.window_id==$w) | .label'; }
assert_eq $slug5 "$(winlabel $ORCH_SESSION)" "tab starts in session A"
wait_for $run5/events.tsv $'A\tfinished' 15
sA=$ORCH_SESSION
ownw=$(rex block ls -s $sA --json | jq -r --arg b $REX_BLOCK '.blocks[] | select(.block_id==$b) | .window_id')
drag_window $ORCH_SESSION $ownw $sB; assert_eq 0 $? "drag orchestrator window to B"
err=$(orch-worker-start $run5 B read 0 0 0 0 2>&1 >/dev/null); assert_eq 1 $? "stale ORCH_SESSION -> 1"
assert_contains "$err" "refusing to pick one" "stale ORCH_SESSION named"
assert_eq "$slug5" "$(winlabel $ORCH_SESSION)" "tab did not move on refusal"
export ORCH_SESSION=$sB   # what a stale/hand-set value must be changed to
orch-worker-start $run5 B read 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "start B after drag"
assert_soon $slug5 "tab now in session B" winlabel $sB
assert_soon "" "tab gone from session A" winlabel $sA
assert_eq $sB "$(orch_env_get $run5 SESSION)" "run.env SESSION updated"
assert_soon 2 "both panes in the moved tab" nblocks_in $sB $w5
wait_for $run5/events.tsv $'A\tfinished' 15
# unset ORCH_SESSION: the block alone decides, and drag back works too
unset ORCH_SESSION
drag_window $sB $ownw $sA; assert_eq 0 $? "drag back to A"
orch-worker-start $run5 C x 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "start C after dragging back"
assert_soon $slug5 "tab followed back to A" winlabel $sA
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
assert_soon $((nw+1)) "parallel: one tab" nwin
w6=$(orch_env_get $run6 WINDOW)
assert_soon 2 "parallel: 2 panes" nblocks_in $ORCH_SESSION $w6
assert_eq 1 "$(grep -c '^WINDOW=' $run6/run.env)" "parallel: one WINDOW line"
[[ ! -e $run6/.lock ]]; assert_eq 0 $? "lock removed"
# lock held by a live process -> bounded wait is not tested; a stale lock (dead pid) is taken over
mkdir $run6/.lock; print 999999 > $run6/.lock/pid; print "OWNS: -" > $run6/brief-C.md
orch-worker-start $run6 C r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "stale lock taken over"
[[ ! -e $run6/.lock ]]; assert_eq 0 $? "lock removed after stale takeover"
# --- c2: --group = one tab per group, panes inside; no --group = slug tab; no new session
run7=$(orch-run-new $repo "orchtest groups"); slug7=$(orch_env_get $run7 SLUG)
for w in A B C D; do print "OWNS: -" > $run7/brief-$w.md; done
nw=$(nwin); ns=$(nsess_own)
orch-worker-start --group "task A" $run7 A r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "group A1"
orch-worker-start --group "task B" $run7 B r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "group B1"
orch-worker-start --group "task A" $run7 C r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "group A2"
orch-worker-start $run7 D r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "default group"
wa=$(orch_env_get $run7 WINDOW.task-a); wb=$(orch_env_get $run7 WINDOW.task-b); wd=$(orch_env_get $run7 WINDOW)
assert_soon $((nw+3)) "3 groups -> 3 tabs" nwin
assert_soon 2 "group A tab: 2 panes" nblocks_in $ORCH_SESSION $wa
assert_soon 1 "group B tab: 1 pane" nblocks_in $ORCH_SESSION $wb
assert_soon 1 "default tab: 1 pane" nblocks_in $ORCH_SESSION $wd
assert_soon "task A" "tab named by group" tab_label $ORCH_SESSION $wa
assert_soon $slug7 "default tab named by slug" tab_label $ORCH_SESSION $wd
assert_eq $ns "$(nsess_own)" "groups: no new session"
orch-worker-start --group $run7 E r 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "--group without a name -> 1"
# all tabs of the run follow a dragged orchestrator
sB7=$(rex new $T_PREFIX-orchG --json --cwd /tmp | jq -r .session_id); sA7=$ORCH_SESSION
ow=$(rex block ls -s $sA7 --json | jq -r --arg b $REX_BLOCK '.blocks[] | select(.block_id==$b) | .window_id')
drag_window $sA7 $ow $sB7; assert_eq 0 $? "drag orchestrator to B7"; export ORCH_SESSION=$sB7
$BIN/orch-sync-tab $run7 >/dev/null; assert_eq 0 $? "sync after drag"
ntabs() { rex window ls -s $sB7 --json | jq --arg a $wa --arg b $wb --arg d $wd '[.windows[] | select(.window_id==$a or .window_id==$b or .window_id==$d)] | length'; }
assert_soon 3 "all 3 tabs moved to B" ntabs
# cleanup closes every tab of an old run
ago=$(date -v-10d +%Y%m%d%H%M); find $run7 -exec touch -h -t $ago {} + 2>/dev/null
for r in $ORCH_RUNS/*(N/); do [[ $r != $run7 ]] && find $r -exec touch -h -t $(date +%Y%m%d%H%M) {} + 2>/dev/null; done
rm -f $ORCH_RUNS/CURRENT.*
orch-cleanup >/dev/null
assert_soon 0 "cleanup closed every tab of the run" ntabs
# --- e3: --size N -> even grid (C=round(sqrt(1.5N)) columns, R=ceil(N/C) rows); no --size -> old behaviour
spread() { # session window -> max/min pane area, rounded to 2 decimals (empty if the pane count is off)
  rex window inspect -s $1 $2 --json | jq -r '[.. | objects | select(has("block_id") and has("rect")) | .rect | (.[2]*.[3])] | if length == 0 or min <= 0 then "" else (((max/min)*100|round)/100) end'
}
grid_test() { # N spread-limit
  local n=$1 lim=$2 r w i
  r=$(orch-run-new $repo "orchtest grid$n")
  for i in {1..$n}; do print "OWNS: -" > $r/brief-W$i.md; done
  for i in {1..$n}; do
    orch-worker-start --size $n --group g $r W$i r 0 0 0 0 >/dev/null 2>&1 || { assert_eq 0 1 "grid $n: start W$i"; return; }
  done
  w=$(orch_env_get $r WINDOW.g)
  assert_eq $n "$(orch_env_get $r SIZE.g)" "grid $n: SIZE recorded"
  assert_soon $n "grid $n: $n panes" nblocks_in $ORCH_SESSION $w
  local sp; sp=$(spread $ORCH_SESSION $w)
  [[ -n $sp ]] && (( sp <= lim )); assert_eq 0 $? "grid $n: spread $sp <= $lim"
}
grid_test 6 1.3
grid_test 12 1.3
grid_test 7 2
orch-worker-start --size 0 $run7 E r 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "--size 0 -> 1"
orch-worker-start --size 101 $run7 E r 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "--size 101 -> 1"
orch-worker-start --size x $run7 E r 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "--size x -> 1"
orch-worker-start --size $run7 E r 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "--size without a number -> 1"
# no --size: old behaviour, no SIZE recorded, right pane count
run9=$(orch-run-new $repo "orchtest nosize")
for i in 1 2 3 4 5; do print "OWNS: -" > $run9/brief-W$i.md; orch-worker-start --group g $run9 W$i r 0 0 0 0 >/dev/null 2>&1; done
w9=$(orch_env_get $run9 WINDOW.g)
assert_eq "" "$(orch_env_get $run9 SIZE.g)" "no --size: no SIZE recorded"
assert_soon 5 "no --size: 5 panes" nblocks_in $ORCH_SESSION $w9
# --size on a later worker of a tab made without it is ignored
print "OWNS: -" > $run9/brief-W6.md; orch-worker-start --size 6 --group g $run9 W6 r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "late --size ignored, start ok"
assert_eq "" "$(orch_env_get $run9 SIZE.g)" "late --size: still no SIZE"
assert_soon 6 "late --size: 6 panes" nblocks_in $ORCH_SESSION $w9
# no --size: N = distinct @W on unfinished cards of map.md (4 -> 2x2)
write_map() { # run
  cat > $1/map.md <<'EOF'
# t
--- slice 1
## Column
- [~] a #a @W1 · done when: x
- [ ] b #b @W2 <a · done when: x
- [!] c #c @W3 · done when: ask @Nobody
- [ ] d #d @W4 · done when: x
- [ ] d2 #d2 @W4 · done when: x
- [x] e #e @W5 · done when: x

## @mechanism
- [ ] not a card @W6
EOF
}
run10=$(orch-run-new $repo "orchtest mapsize"); write_map $run10
for i in 1 2 3 4; do print "OWNS: -" > $run10/brief-W$i.md; orch-worker-start $run10 W$i r 0 0 0 0 >/dev/null 2>&1 || assert_eq 0 1 "mapsize: start W$i"; done
w10=$(orch_env_get $run10 WINDOW)
assert_eq 4 "$(orch_env_get $run10 SIZE.-)" "map: SIZE=4 recorded"
assert_soon 4 "map: 4 panes" nblocks_in $ORCH_SESSION $w10
sp=$(spread $ORCH_SESSION $w10)
[[ -n $sp ]] && (( sp <= 1.3 )); assert_eq 0 $? "map: even 2x2, spread $sp"
cols10() { rex window inspect -s $ORCH_SESSION $w10 --json | jq -c '[.. | objects | select(has("block_id") and has("rect")) | .rect] | [([.[][0]] | unique | length), ([.[][1]] | unique | length)]'; }
assert_soon '[2,2]' "map: 2 columns x 2 rows" cols10
# --group uses the same N; --size wins over the map
run11=$(orch-run-new $repo "orchtest mapgroup"); write_map $run11
print "OWNS: -" > $run11/brief-W1.md; orch-worker-start --group g $run11 W1 r 0 0 0 0 >/dev/null 2>&1
assert_eq 4 "$(orch_env_get $run11 SIZE.g)" "map + --group: SIZE=4"
print "OWNS: -" > $run11/brief-W2.md; orch-worker-start --size 6 --group h $run11 W2 r 0 0 0 0 >/dev/null 2>&1
assert_eq 6 "$(orch_env_get $run11 SIZE.h)" "--size wins over map"
# one worker on the map: old behaviour
run12=$(orch-run-new $repo "orchtest mapone")
print -r -- $'# t\n## C\n- [ ] a #a @W1 · done when: x' > $run12/map.md
print "OWNS: -" > $run12/brief-W1.md; orch-worker-start $run12 W1 r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "mapone: start"
assert_eq "" "$(orch_env_get $run12 SIZE.-)" "map with 1 worker: no SIZE"
# worker prompt forbids co-author trailers and commands outside the project
assert_contains "$(cat $ORCH_BIN/orch-worker-start 2>/dev/null || cat $BIN/orch-worker-start)" "Do not add Co-Authored-By" "prompt forbids Co-Authored-By"
# --- d5: lock tests
run8=$(orch-run-new $repo "orchtest lockrace")
# (1) several contenders take over the lock of a dead pid: the critical sections never overlap, every one runs
mkdir $run8/.lock; print "999999|dead" > $run8/.lock/pid
crit=$tmp/crit; : > $crit
for n in 1 2 3 4 5 6; do
  zsh -c '$1/orch-sync-tab --lock $2 $$ && { print "in $$" >> $3; sleep 0.4; print "out $$" >> $3; rm -rf $2/.lock; }' x $BIN $run8 $crit &
  eval "lp$n=$!"
done
wait $lp1 $lp2 $lp3 $lp4 $lp5 $lp6
assert_eq "in out in out in out in out in out in out" "$(cut -d' ' -f1 $crit | tr '\n' ' ' | sed 's/ $//')" "dead-lock takeover: exactly serialized, nobody lost"
leftovers=($run8/.lock $run8/.lock.dead.*(N)); [[ ! -e $run8/.lock ]] && leftovers=($run8/.lock.dead.*(N))
assert_eq 0 $#leftovers "no lock or .lock.dead.* left"
# (2) lock info records "pid|start time" of the owner
$BIN/orch-sync-tab --lock $run8 $$; assert_eq 0 $? "take free lock"
assert_eq "$$" "$(cut -d'|' -f1 $run8/.lock/pid)" "lock records owner pid"
assert_contains "$(cat $run8/.lock/pid)" "|" "lock records owner start time"
# a live owner is waited for, then reported (not stolen)
err=$(LOCK_TRIES=5 $BIN/orch-sync-tab --lock $run8 99999 2>&1); assert_eq 1 $? "live lock not stolen"
assert_contains "$err" "cannot take" "live lock: clear error"
rm -rf $run8/.lock
# (3) same pid, other process (start time differs) = dead owner
mkdir $run8/.lock; print "$$|Thu Jan  1 00:00:00 1970" > $run8/.lock/pid
$BIN/orch-sync-tab --lock $run8 $$; assert_eq 0 $? "reused pid is not a live owner"; rm -rf $run8/.lock
# (4) lock dir without any pid (owner died between mkdir and write): taken once older than 10 s
mkdir $run8/.lock; touch -t $(date -v-1M +%Y%m%d%H%M) $run8/.lock
$BIN/orch-sync-tab --lock $run8 $$; assert_eq 0 $? "pid-less old lock taken over"; rm -rf $run8/.lock
# (5) the sync tool itself takes the lock with its own pid, and a background sync cannot move a tab while a start holds the lock
print "OWNS: -" > $run8/brief-A.md
orch-worker-start $run8 A r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "start A (run8)"
w8=$(orch_env_get $run8 WINDOW); sA8=$ORCH_SESSION
sB8=$(rex new $T_PREFIX-orchL --json --cwd /tmp | jq -r .session_id)
o8=$(rex block ls -s $sA8 --json | jq -r --arg b $REX_BLOCK '.blocks[] | select(.block_id==$b) | .window_id')
drag_window $sA8 $o8 $sB8; assert_eq 0 $? "drag orchestrator (lock test)"; export ORCH_SESSION=$sB8
$BIN/orch-sync-tab --lock $run8 $$     # a "start" is mid-way
$BIN/orch-sync-tab $run8 >/dev/null 2>&1 &
sp=$!
sleep 1.5
assert_eq "$(orch_env_get $run8 SLUG)" "$(tab_label $sA8 $w8)" "tab did not move while the lock is held"
kill -0 $sp 2>/dev/null; assert_eq 0 $? "sync waits for the lock"
rm -rf $run8/.lock; wait $sp
assert_soon "$(orch_env_get $run8 SLUG)" "tab moved after the lock was released" tab_label $sB8 $w8
[[ ! -e $run8/.lock ]]; assert_eq 0 $? "sync released its lock"
# --- h3: rex window rename keeps failing -> tab closed, rolled back, retry works
run9=$(orch-run-new $repo "orchtest rename"); slug9=$(orch_env_get $run9 SLUG)
print "OWNS: a.txt" > $run9/brief-A.md
rshim=$(mk_tmp)
print -r -- '#!/bin/sh
[ "$1 $2" = "window rename" ] && [ -n "$FAIL_RENAME" ] && exit 1
exec "'${realrex}'" "$@"' > $rshim/rex; chmod +x $rshim/rex
nw=$(nwin)
FAIL_RENAME=1 PATH=$rshim:$PATH orch-worker-start $run9 A x 1 1 1 1 >/dev/null 2>&1; assert_eq 1 $? "rename fails -> 1"
assert_soon $nw "rename fail: no tab left" nwin
assert_eq "" "$(cat $run9/workers.tsv)" "rename fail: workers.tsv clean"
[[ ! -e $run9/wt-A ]]; assert_eq 0 $? "rename fail: wt-A removed"
git -C $repo show-ref --quiet refs/heads/orch/$slug9/A; assert_eq 1 $? "rename fail: branch removed"
assert_eq "" "$(orch_env_get $run9 WINDOW)" "rename fail: no WINDOW in run.env"
orch-worker-start $run9 A x 1 1 1 1 >/dev/null 2>&1; assert_eq 0 $? "rename fail: retry ok"

# --- h1: sync-tab does not move a tab whose label changed
run10=$(orch-run-new $repo "orchtest relabel"); slug10=$(orch_env_get $run10 SLUG)
print "OWNS: -" > $run10/brief-A.md
orch-worker-start $run10 A r 0 0 0 0 >/dev/null 2>&1; assert_eq 0 $? "start A (run10)"
w10=$(orch_env_get $run10 WINDOW); sA10=$ORCH_SESSION
sB10=$(rex new $T_PREFIX-orchH --json --cwd /tmp | jq -r .session_id)
o10=$(rex block ls -s $sA10 --json | jq -r --arg b $REX_BLOCK '.blocks[] | select(.block_id==$b) | .window_id')
rex window rename -s $sA10 $w10 "mine" >/dev/null 2>&1
drag_window $sA10 $o10 $sB10; assert_eq 0 $? "drag orchestrator (relabel test)"; export ORCH_SESSION=$sB10
err=$($BIN/orch-sync-tab $run10 2>&1 >/dev/null); assert_eq 0 $? "relabelled tab: sync ok"
assert_contains "$err" "not moving" "relabelled tab: warning"
assert_eq "mine" "$(tab_label $sA10 $w10)" "relabelled tab stays"
# --- gate #6: APPROVED, budget cap #2, LINK #5 (the lib's ORCH_TEST_NOGATE is unset here)
unset ORCH_TEST_NOGATE ORCH_TEST_NOAPPROVE
run11=$(orch-run-new $repo "orchtest gate")
print "OWNS: a.txt" > $run11/brief-A.md
err=$(orch-worker-start $run11 A schema 1 1 1 1 2>&1 >/dev/null); assert_eq 1 $? "no APPROVED -> 1"
assert_contains "$err" "orch-approve" "gate message names orch-approve"
[[ ! -e $run11/wt-A ]]; assert_eq 0 $? "no worktree without approval"
out=$(orch-approve $run11); assert_eq 0 $? "orch-approve ok"
assert_eq "${run11:A}/APPROVED" "$out" "orch-approve prints path"
[[ -f $run11/APPROVED ]]; assert_eq 0 $? "APPROVED made"
orch-worker-start $run11 A schema 1 1 1 1 >/dev/null 2>&1; assert_eq 0 $? "approved -> start ok"
export ORCH_MAX_BUDGET=3
print "OWNS: b.txt" > $run11/brief-C.md
err=$(orch-worker-start $run11 C schema 1 1 1 1 2>&1 >/dev/null); assert_eq 1 $? "over budget cap -> 1"
assert_contains "$err" "cap" "cap message"
assert_contains "$err" "\$4" "total in message"
assert_eq "" "$(awk -F'\t' '$1=="C"' $run11/workers.tsv)" "no row for refused C"
export ORCH_MAX_BUDGET=4
orch-worker-start $run11 C schema 1 1 1 1 >/dev/null 2>&1; assert_eq 0 $? "total == cap -> ok"
export ORCH_MAX_BUDGET=1000
# LINK
for bad in /etc ../x a/../../x; do
  print "LINK: $bad" > $run11/brief-D.md
  orch-worker-start $run11 D schema 1 1 1 1 >/dev/null 2>&1; assert_eq 1 $? "LINK '$bad' refused"
done
[[ ! -e $run11/wt-D ]] && [[ -z "$(awk -F'\t' '$1=="D"' $run11/workers.tsv)" ]]; assert_eq 0 $? "refused LINK leaves no worktree/row"
mkdir -p $repo/node_modules/x $repo/cfg; print 1 > $repo/node_modules/x/f; print 2 > $repo/cfg/k.json
print "LINK: node_modules cfg/k.json missing nope/x" > $run11/brief-D.md
orch-worker-start $run11 D schema 1 1 1 1 >/dev/null 2>&1; assert_eq 0 $? "LINK start ok"
[[ -L $run11/wt-D/node_modules && -L $run11/wt-D/cfg/k.json ]]; assert_eq 0 $? "links made"
assert_eq "$repo/node_modules" "$(readlink $run11/wt-D/node_modules)" "link is absolute into project"
[[ ! -e $run11/wt-D/missing && ! -e $run11/wt-D/nope ]]; assert_eq 0 $? "missing paths skipped"
assert_eq "" "$(git -C $run11/wt-D status --porcelain | grep -v 'a.txt')" "links not seen as worker changes"
finish
