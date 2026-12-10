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
check W1 limit
check W2 limit
assert_contains "$(cat $run/result-W1.md)" "SUMMARY: out of quota" "W1 SUMMARY says out of quota"
assert_contains "$(cat $run/result-W2.md)" "SUMMARY: out of quota" "W2 SUMMARY says out of quota"
assert_contains "$(cat $run/result-W1.md)" "SUMMARY: " "W1 result has SUMMARY"
assert_contains "$(cat $run/result-W1.md)" "You've hit your limit" "W1 keeps the original error"

# account used by each turn goes to log.md, masked; "(account changed)" when it differs from the previous turn (#15)
run=$(orch-run-new $repo "orchtest account")
acct() { # W plan-line -> that worker's account line in log.md
  printf 'OWNS: bin/\nCHECK: true\n' > $run/brief-$1.md
  print -r -- $2 > $run/plan-$1
  FAKE_PLAN=$run/plan-$1 orch-worker-start $run $1 acct 1 1 0 1 >/dev/null
  wait_for $run/events.tsv "^$1"$'\tfinished' 20
  grep -- " $1: account " $run/log.md | sed 's/^- [0-9:]* //'
}
assert_eq "A1: account t***@example.com" "$(acct A1 :)" "short default email masked"
assert_eq "A2: account ali***@corp.test (account changed)" "$(acct A2 FAKE_EMAIL=alice@corp.test)" "changed account flagged"
assert_eq "A3: account ali***@corp.test" "$(acct A3 FAKE_EMAIL=alice@corp.test)" "same account not flagged"
assert_eq "A4: account unknown" "$(acct A4 FAKE_AUTH=fail)" "auth status error"
assert_contains "$(grep $'^A4\tfinished' $run/events.tsv)" $'\tsuccess\texit=0' "auth error does not break the turn"
assert_eq "A5: account ali***@corp.test" "$(acct A5 FAKE_EMAIL=alice@corp.test)" "unknown does not reset last account"
assert_eq "A6: account ali***@corp.test (account changed)" "$(acct A6 FAKE_EMAIL=alicia@corp.test)" "same mask, different account flagged"
assert_not_contains "$(cat $run/log.md $run/account.last)" "alice@" "full email never stored"
finish
