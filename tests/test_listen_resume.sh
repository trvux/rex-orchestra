#!/bin/zsh
source ${0:A:h}/lib.sh
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
tmp=$(mk_tmp)
export FAKE_ARGS_LOG=$tmp/args
osj=$(rex new $T_PREFIX-orch --json --cwd /tmp)
export ORCH_SESSION=$(print -r -- $osj | jq -r .session_id)
export REX_BLOCK=$(print -r -- $osj | jq -r '.initial_windows[0].block_ids[0]')
repo=$(mk_repo)
run=$(orch-run-new $repo "orchtest resume")

# --- listen: only workers of this run, from the start of the file, live
print -r -- $'A\t-\tx' > $run/workers.tsv
print -r -- $'A\tstarted\t1' >> $run/events.tsv
$BIN/orch-listen $run > $tmp/listen &   # direct, so $! is the script itself
lp=$!
sleep 0.5
print -r -- $'Z\tstarted\t1' >> $run/events.tsv
print -r -- $'A\tfinished\t1\tsuccess\texit=0\tdenials=0' >> $run/events.tsv
wait_for $tmp/listen $'A\tfinished' 5
kill $lp 2>/dev/null
assert_eq $'A\tstarted\t1\nA\tfinished\t1\tsuccess\texit=0\tdenials=0' "$(cat $tmp/listen)" "listen filters and follows"
: > $run/workers.tsv; : > $run/events.tsv

# --- a6: orch-listen drags the run's tab after the orchestrator, silently
sA=$ORCH_SESSION
sB=$(rex new $T_PREFIX-orchB --json --cwd /tmp | jq -r .session_id)
runL=$(orch-run-new $repo "orchtest listen drag"); slugL=$(orch_env_get $runL SLUG)
print "OWNS: -" > $runL/brief-A.md
orch-worker-start $runL A x 0 0 0 0 >/dev/null 2>&1
wait_for $runL/events.tsv $'A\tfinished' 15
winL=$(orch_env_get $runL WINDOW)
tablabel() { rex window ls -s $1 --json | jq -r --arg w $winL '.windows[] | select(.window_id==$w) | .label'; }
assert_eq $slugL "$(tablabel $sA)" "tab in A before the drag"
unset ORCH_SESSION   # a real orchestrator has none: the block alone says where it is
$BIN/orch-listen $runL > $tmp/listen2 2>&1 &
lp2=$!
ownw=$(rex block ls -s $sA --json | jq -r --arg b $REX_BLOCK '.blocks[] | select(.block_id==$b) | .window_id')
drag_window $sA $ownw $sB; assert_eq 0 $? "drag orchestrator to B"
i=0; while (( i < 80 )) && [[ -z $(tablabel $sB) ]]; do sleep 0.1; i=$((i+1)); done
assert_eq $slugL "$(tablabel $sB)" "tab followed the orchestrator to B within seconds"
assert_eq "" "$(tablabel $sA)" "tab left A"
assert_eq $sB "$(orch_env_get $runL SESSION)" "SESSION snapshot updated"
# d2: the background loop (a child of listen that is not tail) must be gone after listen stops. A child that is
# reparented to pid 1 is invisible to pgrep -P, so take its pid BEFORE and ask kill -0 AFTER.
loop_of() { local p; for p in $(pgrep -P $1); do [[ $(ps -o comm= -p $p) != *tail* ]] && print -r -- $p; done; }
dead_soon() { local i=0; while (( i < 60 )); do kill -0 $1 2>/dev/null || return 0; sleep 0.1; i=$((i+1)); done; return 1; }
loop2=$(loop_of $lp2); [[ -n $loop2 ]]; assert_eq 0 $? "found the background loop pid"
kill $lp2 2>/dev/null
dead_soon $loop2; assert_eq 0 $? "SIGTERM: loop gone"
# SIGKILL runs no trap: the loop notices the dead parent itself
$BIN/orch-listen $runL > $tmp/listen3 2>&1 &
lp3=$!; sleep 0.5; loop3=$(loop_of $lp3); [[ -n $loop3 ]]; assert_eq 0 $? "loop 3 found"
kill -9 $lp3 2>/dev/null
dead_soon $loop3; assert_eq 0 $? "SIGKILL: loop exits by itself"
assert_eq "" "$(cat $tmp/listen3 | grep -v $'^A\t')" "loop printed nothing but events"
# run dir cleaned up (run.env gone): the loop stops
$BIN/orch-listen $runL > $tmp/listen4 2>&1 &
lp4=$!; sleep 0.5; loop4=$(loop_of $lp4); [[ -n $loop4 ]]; assert_eq 0 $? "loop 4 found"
mv $runL/run.env $runL/run.env.gone
dead_soon $loop4; assert_eq 0 $? "run.env gone: loop exits"
mv $runL/run.env.gone $runL/run.env
kill $lp4 2>/dev/null
# only events reached stdout: the 6 events written earlier for this run's worker, nothing from the sync loop
assert_eq "$(grep -c . $runL/events.tsv)" "$(grep -c . $tmp/listen2)" "listen printed events only"
export ORCH_SESSION=$sB
# --- resume
print "OWNS: a" > $run/brief-A.md
orch-worker-start $run A x 0 0 0 1 >/dev/null
wait_for $run/events.tsv $'A\tfinished\t1' 15
sid=$(awk -F'\t' '$1=="A"{s=$14} END{print s}' $run/metrics.tsv)
assert_contains "$sid" "fake-" "sid recorded"

blk=$(orch_worker_field $run A 2); win=$(orch_env_get $run WINDOW)
assert_eq 1 "$(rex block ls -s $ORCH_SESSION --json | jq --arg b $blk --arg w $win '[.blocks[] | select(.block_id==$b and .window_id==$w)] | length')" "worker pane is in the run tab"
orch-worker-resume $run A -- "fix this: check FAIL" >/dev/null; assert_eq 0 $? "resume 1"
wait_for $run/events.tsv $'A\tfinished\t2' 15; assert_eq 0 $? "run 2 finished"
assert_contains "$(tail -1 $FAKE_ARGS_LOG)" $'--resume\t'"$sid" "resume passes sid"
assert_contains "$(tail -1 $FAKE_ARGS_LOG)" "fix this: check FAIL" "resume passes message"

orch-worker-resume $run A --allow Write --allow 'Bash(npm test:*)' -- "permission granted" >/dev/null; assert_eq 0 $? "allow resume"
wait_for $run/events.tsv $'A\tfinished\t3' 15
assert_contains "$(tail -1 $FAKE_ARGS_LOG)" $'--allowedTools\tWrite\tBash(npm test:*)' "allowedTools passed"

orch-worker-resume $run A -- "attempt 2" >/dev/null; assert_eq 0 $? "resume 2 (grant did not count)"
wait_for $run/events.tsv $'A\tfinished\t4' 15
out=$(orch-worker-resume $run A -- "attempt 3"); code=$?
assert_eq 3 $code "third fix resume -> 3"
assert_eq $'LIMIT\tA' "$out" "LIMIT printed"
assert_eq 4 "$(grep -c $'^A\tstarted' $run/events.tsv)" "no run started after LIMIT"
out=$(orch-worker-resume $run A --allow Read -- "grant still works"); assert_eq 0 $? "grant after limit still ok"
wait_for $run/events.tsv $'A\tfinished\t5' 15
assert_eq $blk "$(orch_worker_field $run A 2)" "resume keeps the same pane"

# resume removes only W from verified.txt (must re-verify). First make A really pass verify.
printf 'OWNS: a\nCHECK: test -f a\n' > $run/brief-A.md
wtA=$(orch_worker_field $run A 10)
print x > $wtA/a && git -C $wtA add a && git -C $wtA -c user.name=w -c user.email=w@w commit -qm a
orch-verify $run A > $tmp/verify1 2>&1; assert_eq 0 $? "A passes verify: $(grep FAIL $tmp/verify1)"
assert_eq A "$(cat $run/verified.txt)" "passing verify lists A"
print -r -- $'B\nA\nC' > $run/verified.txt
orch-worker-resume $run A --allow Read -- "drop verified" >/dev/null; assert_eq 0 $? "resume with verified.txt"
assert_eq $'B\nC' "$(cat $run/verified.txt)" "resume drops A from verified.txt, keeps others"
wait_for $run/events.tsv $'A\tfinished\t6' 15; assert_eq 0 $? "run 6 finished"
orch-verify $run A > $tmp/verify2 2>&1; assert_eq 0 $? "A passes verify again: $(grep FAIL $tmp/verify2)"
assert_eq $'B\nC\nA' "$(cat $run/verified.txt)" "passing verify lists A again"

print -r -- $'A\tstarted\t7' >> $run/events.tsv
orch-worker-resume $run A --allow Read -- "x" >/dev/null 2>&1; assert_eq 1 $? "busy worker -> 1"
finish
