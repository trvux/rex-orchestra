#!/bin/zsh
# orch-status and orch-stop, on a run dir built by hand (no Rex).
source ${0:A:h}/lib.sh
unset ORCH_MAX_BUDGET REX_BLOCK
export ORCH_NO_SANDBOX=1
tmp=$(mk_tmp)
export ORCH_RUNS=$tmp/runs
proj=$(cd $(mk_repo) && pwd -P)
run=$ORCH_RUNS/r1; mkdir -p $run; run=${run:A}
base=$(git -C $proj rev-parse HEAD)
print -r -- "PROJECT=$proj"$'\n'"SLUG=demo"$'\n'"BRANCH=orch/demo/main"$'\n'"BASE=$base" > $run/run.env
git -C $proj worktree add -q -b orch/demo/main $run/wt-main $base
: > $run/workers.tsv; : > $run/events.tsv; : > $run/log.md
print -r -- $'W\trun\tmodel\teffort\tsubtype\texit\tnum_turns\tduration_ms\tcost_usd\tinput_tokens\toutput_tokens\tcache_read\tcache_create\tsession_id\taccount' > $run/metrics.tsv
add_worker() { print -r -- "$1"$'\t-\tworker\tsonnet\tlow\tauto\t5\t1\t'"$proj"$'\t-' >> $run/workers.tsv; }
next_line() { orch-status $run | grep '^next:'; }
row() { orch-status $run | grep "^$1 " | tr -s ' '; }
finished_lines() { grep -c "^$1"$'\tfinished\t' $run/events.tsv; }

# --- status: empty run, default run, errors
out=$(orch-status $run); assert_eq 0 $? "status: empty run"
assert_contains "$out" "demo" "status: slug"
assert_contains "$out" "approved  no" "status: not approved"
assert_contains "$out" "next: get the user's approval" "status: next is approval"
date +%FT%T > $run/APPROVED
assert_contains "$(next_line)" "start the workers" "status: next is start"
print -r -- $run > $ORCH_RUNS/CURRENT.abc
assert_contains "$(REX_BLOCK=block:abc $BIN/orch-status)" "demo" "status: default run from CURRENT.<block>"
$BIN/orch-status >/dev/null 2>&1; assert_eq 1 $? "status: no REX_BLOCK, no arg"
REX_BLOCK=block:zzz $BIN/orch-status >/dev/null 2>&1; assert_eq 1 $? "status: no pointer"
orch-status $tmp/nope >/dev/null 2>&1; assert_eq 1 $? "status: not a run"

# --- stop a really running worker
add_worker A
print 'print $$ > '$tmp'/claude.pid; FAKE_SLEEP=30' > $tmp/plan
FAKE_PLAN=$tmp/plan $BIN/orch-worker-exec $run A -- do it > $tmp/pane 2>&1 &
execpid=$!
wait_for $run/A.1.jsonl '"assistant"' 15; assert_eq 0 $? "worker is running"
assert_eq "$execpid" "$(head -1 $run/A.pid 2>/dev/null)" "pid file holds the wrapper pid"
assert_eq 2 "$(wc -l < $run/A.pid | tr -d ' ')" "pid file has a start-time line"
assert_contains "$(row A)" "running" "status: running"
assert_contains "$(next_line)" "wait for A" "status: next is wait"
before=$(ls -a $run; cat $run/events.tsv $run/log.md)
orch-status $run >/dev/null
assert_eq "$before" "$(ls -a $run; cat $run/events.tsv $run/log.md)" "status writes nothing"
t0=$SECONDS
out=$(ORCH_STOP_GRACE=5 $BIN/orch-stop $run A); assert_eq 0 $? "stop: exit 0"
assert_eq $'STOPPED\tA' "$out" "stop: says stopped"
(( SECONDS - t0 < 20 )); assert_eq 0 $? "stop: did not wait for the worker to finish"
wait $execpid 2>/dev/null
kill -0 $(<$tmp/claude.pid) 2>/dev/null; assert_eq 1 $? "stop: claude process is gone"
assert_eq 1 "$(finished_lines A)" "stop: exactly one finished line"
assert_eq stopped "$(awk -F'\t' '$1=="A" && $2=="finished"{print $4}' $run/events.tsv)" "stop: subtype stopped"
assert_eq "STATUS: failed" "$(head -1 $run/result-A.md)" "stop: result says failed"
assert_contains "$(awk -F'\t' '$1=="A"{print $14}' $run/metrics.tsv)" "fake-" "stop: session id kept for resume"
[[ ! -e $run/A.pid && ! -e $run/A.pids && ! -e $run/A.stop ]]; assert_eq 0 $? "stop: pid files removed"
assert_contains "$(row A)" "stopped" "status: stopped"
assert_contains "$(next_line)" "A was stopped" "status: next after stop"
out=$(orch-stop $run A); assert_eq 0 $? "stop again: exit 0"
assert_eq $'NOT-RUNNING\tA' "$out" "stop again: says not running"
assert_eq 1 "$(finished_lines A)" "stop again: still one finished line"
assert_eq "no worker is running" "$(orch-stop $run --all)" "--all with nothing running"
orch-stop $run Z >/dev/null 2>&1; assert_eq 1 $? "stop: unknown worker"
orch-stop $run >/dev/null 2>&1; assert_eq 1 $? "stop: usage"

# --- normal finish removes the pid file; status costs, fixes, verify, merge
: > $run/workers.tsv; add_worker B
$BIN/orch-worker-exec $run B -- do it >/dev/null 2>&1
[[ ! -e $run/B.pid && ! -e $run/B.pids ]]; assert_eq 0 $? "normal exit removes pid files"
assert_contains "$(row B)" 'finished success 0/2 no - $0.01' "status: finished row"
assert_eq "next: orch-verify $run B" "$(next_line)" "status: next is verify"
print -r -- "- 10:00 verify B: 1 failed" >> $run/log.md
assert_contains "$(next_line)" "B failed verify: orch-worker-resume" "status: next after failed verify"
print -r -- $'B\tfix\tx\nB\tfix\ty' > $run/resumes.tsv
assert_contains "$(row B)" "2/2" "status: fix resumes counted"
assert_contains "$(next_line)" "ask the user" "status: out of fix resumes"
# cumulative cost of a resumed session: 0.10 then 0.25 is 0.25, not 0.35
m() { print -r -- "B"$'\t'"$1"$'\tsonnet\tlow\tsuccess\t0\t1\t1\t'"$2"$'\t1\t1\t1\t1\tsame\t?'; }
{ head -1 $run/metrics.tsv; m 1 0.10; m 2 0.25 } > $run/metrics.new && mv $run/metrics.new $run/metrics.tsv
assert_contains "$(orch-status $run)" 'cost      $0.25 spent; worker budgets $1 of cap $10' "status: cumulative cost and caps"

# merged worker with its own branch -> review steps
git -C $proj branch orch/demo/B orch/demo/main
print -r -- "B"$'\t-\tworker\tsonnet\tlow\tauto\t5\t1\t'"$proj"$'\t'"$run/wt-B" > $run/workers.tsv
print B > $run/verified.txt
assert_eq "next: orch-merge $run B" "$(next_line)" "status: next is merge"
print B > $run/merged.txt
assert_contains "$(next_line)" "write $run/review.md" "status: next is review.md"
print try > $run/review.md
assert_eq "next: orch-review $run" "$(next_line)" "status: next is review"
head=$(git -C $proj rev-parse orch/demo/main)
print -r -- $'PASS\t'$head > $run/verdict
assert_contains "$(orch-status $run)" "PASS at ${head[1,7]} (matches HEAD)" "status: verdict matches"
assert_eq "next: orch-ship $run" "$(next_line)" "status: next is ship"

# stage.md: orch-ship refuses without a PASS from orch-stage for HEAD, so status must say stage first
print 'STAGE: true' > $run/stage.md
assert_contains "$(orch-status $run)" "staging   not staged" "status: not staged"
assert_contains "$(next_line)" "next: orch-stage $run" "status: next is stage"
print -r -- $'FAIL\t'$head > $run/staged
assert_contains "$(orch-status $run)" "staging   FAIL at ${head[1,7]}" "status: staging failed"
assert_contains "$(next_line)" "staging failed" "status: next is fix staging"
assert_contains "$(next_line)" "orch-stage $run" "status: then stage again"
print -r -- $'PASS\t'$base > $run/staged
[[ $base == $head ]] && print -r -- $'PASS\t0000000000000000' > $run/staged
assert_contains "$(orch-status $run)" "stale" "status: staging stale"
assert_contains "$(next_line)" "next: orch-stage $run" "status: stale staging -> stage again"
rm $run/verdict $run/staged
assert_contains "$(next_line)" "next: orch-stage $run" "status: stage comes before review"
print -r -- $'PASS\t'$head > $run/staged
assert_eq "next: orch-review $run" "$(next_line)" "status: staged -> review"
print -r -- $'PASS\t'$head > $run/verdict
assert_eq "next: orch-ship $run" "$(next_line)" "status: staged and reviewed -> ship"
rm $run/stage.md $run/staged

print -r -- "- 10:01 ship: PR https://x/1 (${head[1,7]})" >> $run/log.md
assert_contains "$(next_line)" "shipped" "status: already shipped"
git -C $run/wt-main -c user.name=t -c user.email=t@t commit -q --allow-empty -m more
assert_contains "$(orch-status $run)" "stale" "status: verdict stale"
assert_eq "next: orch-review $run" "$(next_line)" "status: stale verdict -> review again"

# --- pid reuse: a pid file naming a live process that does not hold it is never signalled
: > $run/workers.tsv; add_worker C
sleep 30 &
other=$!
print -r -- $'C\tstarted\t1' >> $run/events.tsv
print -r -- "$other"$'\nMon Jan  1 00:00:00 2001' > $run/C.pid
assert_contains "$(row C)" "died" "status: died"
assert_contains "$(next_line)" "orch-stop $run C" "status: next for a dead worker"
out=$(orch-stop $run C); assert_eq 0 $? "stop dead worker: exit 0"
assert_eq $'NOT-RUNNING\tC' "$out" "stop dead worker: not running"
kill -0 $other 2>/dev/null; assert_eq 0 $? "reused pid not killed"
kill $other 2>/dev/null
assert_eq 1 "$(finished_lines C)" "dead worker recorded once"
assert_eq "STATUS: failed" "$(head -1 $run/result-C.md)" "dead worker: result failed"
orch-stop $run C >/dev/null; assert_eq 1 "$(finished_lines C)" "dead worker: re-run adds nothing"

# --- --all stops every running worker; a child that ignores TERM is killed
: > $run/workers.tsv; add_worker D; add_worker E
print 'trap "" TERM; FAKE_SLEEP=30' > $tmp/stubborn
print 'FAKE_SLEEP=30' > $tmp/plain
FAKE_PLAN=$tmp/stubborn $BIN/orch-worker-exec $run D -- do it >/dev/null 2>&1 &
d=$!
FAKE_PLAN=$tmp/plain $BIN/orch-worker-exec $run E -- do it >/dev/null 2>&1 &
e=$!
wait_for $run/D.1.jsonl '"assistant"' 15; wait_for $run/E.1.jsonl '"assistant"' 15
out=$(ORCH_STOP_GRACE=2 $BIN/orch-stop $run --all); assert_eq 0 $? "--all: exit 0"
assert_eq $'STOPPED\tD\nSTOPPED\tE' "$out" "--all: both stopped"
wait $d $e 2>/dev/null
assert_eq "1 1" "$(finished_lines D) $(finished_lines E)" "--all: one finished line each"

# --- the ps path, with a stub that behaves like macOS ps: lstart is padded with spaces and depends on TZ and locale
mkdir $tmp/psbin
print -r -- '#!/bin/sh
case "$*" in
  *lstart*) printf "Thu Dec 10 10:00:00 2026 %s %s    \n" "$TZ" "$LC_ALL" ;;
  *ppid*) cat "$FAKE_PS_TREE" 2>/dev/null ;;
esac' > $tmp/psbin/ps
chmod +x $tmp/psbin/ps
: > $run/workers.tsv; add_worker F
PATH=$tmp/psbin:$PATH TZ=Asia/Tokyo LC_ALL=C FAKE_PLAN=$tmp/plain $BIN/orch-worker-exec $run F -- do it >/dev/null 2>&1 &
f=$!
wait_for $run/F.1.jsonl '"assistant"' 15
assert_contains "$(sed -n 2p $run/F.pid)" "Thu Dec 10" "ps: start time recorded"
out=$(PATH=$tmp/psbin:$PATH TZ=America/Lima LC_ALL=en_US.UTF-8 $BIN/orch-status $run)
assert_contains "$(print -r -- $out | grep '^F ' | tr -s ' ')" "running" "ps: running, seen from another TZ and locale"
# a process only the process table knows about (a grandchild of the wrapper) is stopped too
sleep 30 &
grandchild=$!
print -r -- "$grandchild $f" > $tmp/pstree
out=$(PATH=$tmp/psbin:$PATH TZ=America/Lima FAKE_PS_TREE=$tmp/pstree ORCH_STOP_GRACE=5 $BIN/orch-stop $run F)
assert_eq $'STOPPED\tF' "$out" "ps: stopped"
wait $f 2>/dev/null
wait $grandchild 2>/dev/null
kill -0 $grandchild 2>/dev/null; assert_eq 1 $? "ps: descendant from the process table killed"
assert_eq 1 "$(finished_lines F)" "ps: exactly one finished line"

# a start time that does not match means the pid belongs to someone else
: > $run/workers.tsv; add_worker G
PATH=$tmp/psbin:$PATH FAKE_PLAN=$tmp/plain $BIN/orch-worker-exec $run G -- do it >/dev/null 2>&1 &
g=$!
wait_for $run/G.1.jsonl '"assistant"' 15
good=$(<$run/G.pid)
print -r -- "$g"$'\nMon Jan 1 00:00:00 2001' > $run/G.pid   # rewritten in place: the lock stays
PATH=$tmp/psbin:$PATH $BIN/orch-stop --alive $run G; assert_eq 1 $? "ps: other start time is not alive"
print -r -- $good > $run/G.pid
PATH=$tmp/psbin:$PATH $BIN/orch-stop --alive $run G; assert_eq 0 $? "ps: same start time is alive"
PATH=$tmp/psbin:$PATH ORCH_STOP_GRACE=5 $BIN/orch-stop $run G >/dev/null
wait $g 2>/dev/null

finish
