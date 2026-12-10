#!/bin/zsh
source ${0:A:h}/lib.sh
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
tmp=$(mk_tmp)
repo=$(mk_repo)
mkdir -p $repo/tests && print 'test -f bin/tool' > $repo/tests/t.sh
git -C $repo add . && git -C $repo -c user.name=t -c user.email=t@t commit -qm tests
run=$(orch-run-new $repo "orchtest verify")
C='git -c user.name=w -c user.email=w@w commit -qm'

# each case: name, plan body; worker W<i> with brief OWNS bin/ PROTECTED tests/ CHECK sh tests/t.sh
typeset -A plans
plans[good]="mkdir -p bin && print x > bin/tool && git add . && $C tool"
plans[protected]="mkdir -p bin && print x > bin/tool && print true > tests/t.sh && git add . && $C cheat"
plans[scope]="mkdir -p bin && print x > bin/tool && print y >> README.md && git add . && $C scope"
plans[denied]="mkdir -p bin && print x > bin/tool && git add . && $C d; FAKE_DENIALS='[{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"rm -rf x\"}}]'"
plans[trailer]="mkdir -p bin && print x > bin/tool && git add . && $C t -m 'Co-authored-by: x <x@x>'"
plans[nocommit]=":"
plans[dirty]="mkdir -p bin && print x > bin/tool && git add . && $C t && print junk > bin/junk"
plans[checkfail]="mkdir -p bin && print x > bin/other && git add . && $C other"
plans[maxturns]="mkdir -p bin && print x > bin/tool && git add . && $C t; FAKE_SUBTYPE=error_max_turns FAKE_EXIT=1"
plans[notdone]="mkdir -p bin && print x > bin/tool && git add . && $C t; FAKE_RESULT='STATUS: blocked'"

i=0
typeset -A W_of
for name in good protected scope denied trailer nocommit dirty checkfail maxturns notdone; do
  i=$((i+1)); W=W$i; W_of[$name]=$W
  print -r -- $plans[$name] > $tmp/plan-$name
  printf 'OWNS: bin/\nPROTECTED: tests/\nCHECK: sh tests/t.sh\n' > $run/brief-$W.md
  FAKE_PLAN=$tmp/plan-$name orch-worker-start $run $W $name 1 1 0 1 >/dev/null
done
for name in ${(k)W_of}; do wait_for $run/events.tsv "^${W_of[$name]}"$'\tfinished' 20; done

v() { orch-verify $run $W_of[$1] 2>&1; }
out=$(v good); code=$?
assert_eq 0 $code "good passes"
assert_eq "exit denials status commit scope protected trailer check" "$(print -r -- $out | cut -f1 | tr '\n' ' ' | sed 's/ $//')" "check order"
assert_not_contains "$out" "FAIL" "good has no FAIL"

out=$(v protected); assert_eq 1 $? "protected exit 1"; assert_contains "$out" $'protected\tFAIL\ttests/t.sh' "protected FAIL"
out=$(v scope);     assert_contains "$out" $'scope\tFAIL\tREADME.md' "scope FAIL"
out=$(v denied);    assert_contains "$out" $'denials\tFAIL\t1' "denials FAIL"; assert_contains "$out" $'exit\tok' "denied still exit ok"
out=$(v trailer); c=$?; assert_contains "$out" $'trailer\tFAIL' "trailer FAIL"; assert_eq 1 $c "trailer exit 1"
out=$(v nocommit);  assert_contains "$out" $'commit\tFAIL' "no commit FAIL"
out=$(v dirty);     assert_contains "$out" $'commit\tFAIL\tdirty' "dirty FAIL"
out=$(v checkfail); assert_contains "$out" $'check\tFAIL\texit=1' "check FAIL"
out=$(v maxturns);  assert_contains "$out" $'exit\tFAIL\terror_max_turns' "max turns FAIL"
out=$(v notdone);   assert_contains "$out" $'status\tFAIL' "STATUS not done FAIL"

# consequence-0 worker: no worktree -> commit/scope/protected skipped
printf 'OWNS: -\nCHECK: true\n' > $run/brief-R.md
FAKE_PLAN= orch-worker-start $run R reader 0 0 0 0 >/dev/null
wait_for $run/events.tsv $'^R\tfinished' 15
out=$(orch-verify $run R); assert_eq 0 $? "reader passes"
assert_contains "$out" $'commit\tskip' "reader commit skip"

# brief without CHECK -> check FAIL
printf 'OWNS: bin/\n' > $run/brief-N.md
FAKE_PLAN=$tmp/plan-good orch-worker-start $run N nocheck 1 1 0 1 >/dev/null
wait_for $run/events.tsv $'^N\tfinished' 15
out=$(orch-verify $run N); assert_contains "$out" $'check\tFAIL\tbrief has no CHECK' "missing CHECK"

assert_eq 1 $(grep -cxF $W_of[good] $run/verified.txt) "good listed once in verified.txt"
assert_eq 0 $(grep -cxF $W_of[trailer] $run/verified.txt) "failed worker not in verified.txt"
orch-verify $run $W_of[good] >/dev/null; assert_eq 1 $(grep -cxF $W_of[good] $run/verified.txt) "re-verify no duplicate"
orch-verify $run NOPE >/dev/null 2>&1; assert_eq 2 $? "unknown worker -> 2"
finish
