#!/bin/zsh
# Worker killed by a usage/rate limit: whole handling chain (exec -> metrics/result/events -> verify -> merge).
source ${0:A:h}/lib.sh
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
repo=$(mk_repo)
run=$(orch-run-new $repo "orchtest limit")

# W1: limit line in stream-json; W2: dies without any result line
i=0
for mode in 1 nores; do
  i=$((i+1)); W=W$i
  printf 'OWNS: bin/\nPROTECTED: tests/\nCHECK: true\n' > $run/brief-$W.md
  print "FAKE_LIMIT=$mode" > $run/plan-$W   # worker-start forwards only FAKE_PLAN into the pane
  FAKE_PLAN=$run/plan-$W orch-worker-start $run $W limit-$mode 1 1 0 1 >/dev/null
done
for W in W1 W2; do wait_for $run/events.tsv "^$W"$'\tfinished' 20; done

check() { # W subtype
  local W=$1 st=$2 out c
  assert_contains "$(grep "^$W"$'\t' $run/metrics.tsv)" $'\t'"$st"$'\t1\t' "$W metrics subtype+exit"
  assert_eq 1 $(grep -c "^$W"$'\t' $run/metrics.tsv) "$W one metrics row"
  assert_contains "$(head -1 $run/result-$W.md)" "STATUS: failed" "$W result STATUS failed"
  assert_contains "$(grep "^$W"$'\tfinished' $run/events.tsv)" $'\t'"$st"$'\texit=1' "$W finished event"
  out=$(orch-verify $run $W 2>&1); c=$?
  assert_eq 1 $c "$W verify exit 1 (no crash)"
  assert_contains "$out" $'exit\tFAIL\t'"$st" "$W verify exit FAIL"
  assert_eq 0 $(grep -cxF $W $run/verified.txt 2>/dev/null) "$W not verified"
  out=$(ORCH_TEST_NOGATE= orch-merge $run $W 2>&1); c=$?
  assert_eq 6 $c "$W merge exit 6"
  assert_contains "$out" "REFUSED" "$W merge REFUSED"
}
check W1 error_during_execution
check W2 no_result
finish
