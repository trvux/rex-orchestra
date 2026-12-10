#!/bin/zsh
# f1: orch-worker-exec reports working/done/blocked to Rex via OSC 7501 (app=orch).
source ${0:A:h}/lib.sh
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
tmp=$(mk_tmp)
repo=$(cd $(mk_repo) && pwd -P)
sid=$ORCH_SESSION
# run <tag> <plan-body> -> sets $blk, $run; worker runs in a fresh pane that stays open
start() {
  run=$(orch-run-new $repo "orchtest status $1")
  print "OWNS: -" > $run/brief-A.md
  print -r -- "$2" > $tmp/plan-$1; export FAKE_PLAN=$tmp/plan-$1
  print -r -- $'A\t-\tread\tsonnet\tlow\tauto\t5\t1\t'"$repo"$'\t-\t0' > $run/workers.tsv
  blk=$(rex run -s $sid --focus=false --json -- zsh -c "export ORCH_CLAUDE=$ORCH_CLAUDE FAKE_PLAN=$FAKE_PLAN ORCH_BIN=$BIN; $BIN/orch-worker-exec $run A -- go; sleep 60" | jq -r '.block_ids[0]')
}
rec() { rex block call -s $sid -b $blk program_status '{}' | jq -r '.records[0] | "\(.state)|\(.app)|\(.msg)"'; }
state() { rec | cut -d'|' -f1; }
msg() { rec | cut -d'|' -f3; }

# working, then done with SUMMARY as msg
start ok 'FAKE_SLEEP=3; FAKE_RESULT=$'"'"'STATUS: done\nSUMMARY: finished task A\nCOMMIT: x'"'"
assert_soon working "ok: working" state
assert_contains "$(rec)" "orch|A: read (run 1)" "working msg"
assert_soon done "ok: done" state
assert_contains "$(msg)" "finished task A" "done msg = SUMMARY"
assert_contains "$(cat $run/events.tsv)" $'A\tfinished\t1\tsuccess' "events.tsv intact"
[[ -s $run/result-A.md && -s $run/metrics.tsv ]]; assert_eq 0 $? "result+metrics intact"

# permission denial -> blocked, msg mentions permission
start den 'FAKE_SLEEP=2; FAKE_DENIALS='"'"'[{"tool_name":"Bash","tool_input":{"command":"rm -rf x"}}]'"'"
assert_soon working "den: working" state
assert_soon blocked "den: blocked" state
assert_contains "$(msg)" "permission" "den: msg says permission"
assert_contains "$(msg)" "Bash" "den: msg names the tool"
[[ "$(msg)" != *"rm -rf"* ]]; assert_eq 0 $? "den: msg does not leak the command"

# STATUS: blocked -> blocked
start blk 'FAKE_SLEEP=2; FAKE_RESULT=$'"'"'STATUS: blocked\nSUMMARY: missing information'"'"
assert_soon blocked "blk: blocked" state
assert_contains "$(msg)" "missing information" "blk: msg"
finish
