#!/bin/zsh
source ${0:A:h}/lib.sh
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
tmp=$(mk_tmp)
export FAKE_ARGS_LOG=$tmp/args
osj=$(rex new orchtest-orch --json --cwd /tmp)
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
sB=$(rex new orchtest-orchB --json --cwd /tmp | jq -r .session_id)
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
kill $lp2 2>/dev/null; sleep 1
assert_eq 0 "$(pgrep -P $lp2 | wc -l | tr -d ' ')" "no child left after listen dies"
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
orch-worker-resume $run A -- "sửa lỗi: check FAIL" >/dev/null; assert_eq 0 $? "resume 1"
wait_for $run/events.tsv $'A\tfinished\t2' 15; assert_eq 0 $? "run 2 finished"
assert_contains "$(tail -1 $FAKE_ARGS_LOG)" $'--resume\t'"$sid" "resume passes sid"
assert_contains "$(tail -1 $FAKE_ARGS_LOG)" "sửa lỗi: check FAIL" "resume passes message"

orch-worker-resume $run A --allow Write --allow 'Bash(npm test:*)' -- "đã cho quyền" >/dev/null; assert_eq 0 $? "allow resume"
wait_for $run/events.tsv $'A\tfinished\t3' 15
assert_contains "$(tail -1 $FAKE_ARGS_LOG)" $'--allowedTools\tWrite\tBash(npm test:*)' "allowedTools passed"

orch-worker-resume $run A -- "lần 2" >/dev/null; assert_eq 0 $? "resume 2 (grant did not count)"
wait_for $run/events.tsv $'A\tfinished\t4' 15
out=$(orch-worker-resume $run A -- "lần 3"); code=$?
assert_eq 3 $code "third fix resume -> 3"
assert_eq $'LIMIT\tA' "$out" "LIMIT printed"
assert_eq 4 "$(grep -c $'^A\tstarted' $run/events.tsv)" "no run started after LIMIT"
out=$(orch-worker-resume $run A --allow Read -- "quyền vẫn được"); assert_eq 0 $? "grant after limit still ok"
wait_for $run/events.tsv $'A\tfinished\t5' 15
assert_eq $blk "$(orch_worker_field $run A 2)" "resume keeps the same pane"

print -r -- $'A\tstarted\t6' >> $run/events.tsv
orch-worker-resume $run A --allow Read -- "x" >/dev/null 2>&1; assert_eq 1 $? "busy worker -> 1"
finish
