#!/bin/zsh
# Quota tracking (#17): account column, orch-usage, ACCOUNT-CHANGED and limit resumes.
source ${0:A:h}/lib.sh
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
repo=$(mk_repo)

# --- orch-usage: session cost is cumulative -> per-turn difference; old rows without account
u=$(mk_tmp)
{
  print -r -- $'W\trun\tmodel\teffort\tsubtype\texit\tnum_turns\tduration_ms\tcost_usd\tinput_tokens\toutput_tokens\tcache_read\tcache_create\tsession_id'
  print -r -- $'A\t1\tsonnet\tlow\tsuccess\t0\t3\t1\t0.25\t10\t20\t60\t30\ts1'
  print -r -- $'B\t1\thaiku\tlow\tsuccess\t0\t3\t1\t0.5\t1\t2\t3\t4\ts2\tbob***@x.test'
  print -r -- $'A\t2\tsonnet\tlow\tlimit\t1\t\t\t\t\t\t\t\t\tali***@x.test'
  print -r -- $'A\t3\tsonnet\tlow\tlimit\t1\t1\t1\t0\t0\t0\t0\t0\ts1\tali***@x.test'
  print -r -- $'A\t4\tsonnet\tlow\tsuccess\t0\t3\t1\t0.35\t10\t5\t90\t0\ts1\tali***@x.test'
} > $u/metrics.tsv
out=$(orch-usage $u); assert_eq 0 $? "orch-usage exit 0"
has() { assert_contains $'\n'"$out"$'\n' $'\n'"$1"$'\n' "$2"; }
has $'A\t1\tsonnet\tsuccess\t?\t10\t20\t60\t30\t60.0\t0.2500' "first turn, old row has account ?"
has $'A\t2\tsonnet\tlimit\tali***@x.test\t0\t0\t0\t0\t-\t0.0000' "no_result-style row"
has $'A\t4\tsonnet\tsuccess\tali***@x.test\t10\t5\t90\t0\t90.0\t0.1000' "resumed turn costs the difference"
has $'A\t4\t20\t25\t150\t30\t75.0\t0.3500' "total per worker = last cumulative cost"
has $'B\t1\t1\t2\t3\t4\t37.5\t0.5000' "second worker total"
has $'ali***@x.test\t3\t10\t5\t90\t0\t90.0\t0.1000' "total per account"
has $'?\t1\t10\t20\t60\t30\t60.0\t0.2500' "total for unknown account"

[[ -n $ORCH_TEST_NO_REX ]] && { print "  SKIP needs Rex: account column, ACCOUNT-CHANGED, limit resumes"; finish; exit; }

# --- account column, ACCOUNT-CHANGED, limit resumes
run=$(orch-run-new $repo "orchtest usage")
assert_contains "$(head -1 $run/metrics.tsv)" $'\tsession_id\taccount' "header ends with account"
export FAKE_EMAIL=alice@corp.test
printf 'OWNS: a\nCHECK: true\n' > $run/brief-A.md
plan=$run/plan-A
print -r -- 'FAKE_EMAIL=alice@corp.test' > $plan
FAKE_PLAN=$plan orch-worker-start $run A x 0 0 0 1 >/dev/null
wait_for $run/events.tsv $'A\tfinished\t1' 20
col() { awk -F'\t' -v c=$1 '$1=="A"{v=$c} END{print v}' $run/metrics.tsv; }
assert_eq "ali***@corp.test" "$(col 15)" "account column masked"
turn=1
resume() { # sets $out; waits for the new turn
  out=$(orch-worker-resume $run A -- "$1"); code=$?
  (( code == 0 )) && { turn=$((turn+1)); wait_for $run/events.tsv $'A\tfinished\t'$turn 20; }
}
kind() { tail -1 $run/resumes.tsv | cut -f2; }

resume "same"
assert_eq "" "$out" "same account: silent"
print -r -- 'FAKE_EMAIL=alicia@corp.test' > $plan
FAKE_EMAIL=alicia@corp.test
resume "other, same mask"
assert_eq $'ACCOUNT-CHANGED\tA\tali***@corp.test\tali***@corp.test' "$out" "different account behind the same mask"
assert_eq fix "$(kind)" "still a fix resume"
# both fix resumes used; this turn runs out of quota
print -r -- $'FAKE_EMAIL=bob@x.test\nFAKE_LIMIT=1' > $plan
FAKE_EMAIL=bob@x.test
resume "x"
assert_eq 3 $code "two fixes used -> LIMIT"
assert_not_contains "$out" "ACCOUNT-CHANGED" "nothing resumed, no account line"
out=$(orch-worker-resume $run A --allow Read -- "hits the limit"); turn=$((turn+1))
assert_eq $'ACCOUNT-CHANGED\tA\tali***@corp.test\tbob***@x.test' "$out" "changed account printed"
assert_contains "$(cat $run/log.md)" "ACCOUNT-CHANGED A: ali***@corp.test -> bob***@x.test" "change logged"
wait_for $run/events.tsv $'A\tfinished\t'$turn 20
assert_eq limit "$(col 5)" "metrics subtype limit"
assert_contains "$(tail -1 $run/events.tsv)" $'\tlimit\texit=1' "event subtype limit"
print -r -- 'FAKE_EMAIL=bob@x.test' > $plan
resume "after limit"
assert_eq 0 $code "resume after limit allowed although both fixes are used"
assert_eq limit "$(kind)" "recorded as kind limit"
assert_eq 2 $(grep -c $'^A\tfix\t' $run/resumes.tsv) "limit resume not counted as fix"
assert_eq success "$(col 5)" "turn after limit succeeded"
out=$(orch-worker-resume $run A -- "y"); assert_eq 3 $? "fix limit still applies afterwards"

# auth status failing: skip the comparison, still resume
print -r -- 'FAKE_AUTH=fail' > $plan
export FAKE_AUTH=fail
out=$(orch-worker-resume $run A --allow Read -- "no auth"); assert_eq 0 $? "auth error: still resumes"
turn=$((turn+1)); wait_for $run/events.tsv $'A\tfinished\t'$turn 20
assert_eq "" "$out" "auth error: no ACCOUNT-CHANGED"
assert_eq "?" "$(col 15)" "unknown account is ?"
unset FAKE_AUTH FAKE_EMAIL

# a successful turn that only mentions rate limits is not a limit
print -r -- 'FAKE_RESULT="STATUS: done, added rate limit handling"' > $run/plan-B
printf 'OWNS: b\nCHECK: true\n' > $run/brief-B.md
FAKE_PLAN=$run/plan-B orch-worker-start $run B x 0 0 0 1 >/dev/null
wait_for $run/events.tsv $'B\tfinished\t1' 20
assert_contains "$(grep $'^B\tfinished' $run/events.tsv)" $'\tsuccess\texit=0' "success stays success"
finish
