#!/bin/zsh
# Regression tests for review #2 findings.
source ${0:A:h}/lib.sh
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
tmp=$(mk_tmp)
export FAKE_ARGS_LOG=$tmp/args
export ORCH_MAX_BUDGET=1000   # this test starts many workers; the cap is tested in test_worker.sh
repo=$(mk_repo)
mkdir -p $repo/prot $repo/own && print s > $repo/prot/secret.txt && print o > $repo/own/keep.txt
git -C $repo add . && git -C $repo -c user.name=t -c user.email=t@t commit -qm files
run=$(orch-run-new $repo "orchtest review2")
C='git -c user.name=w -c user.email=w@w commit -qm'
DEF_BRIEF=$'OWNS: own/\nPROTECTED: prot/\nCHECK: true'
start() { # W C4 plan-body [brief]
  print -r -- $3 > $tmp/plan-$1
  print -r -- "${4:-$DEF_BRIEF}" > $run/brief-$1.md
  FAKE_PLAN=$tmp/plan-$1 orch-worker-start $run $1 r 1 1 0 $2 >/dev/null
  wait_for $run/events.tsv "^$1"$'\tfinished' 15
}

# 1 rename of a PROTECTED file
start R 1 "git mv prot/secret.txt own/secret.txt && $C mv"
out=$(orch-verify $run R); assert_contains "$out" $'protected\tFAIL\tprot/secret.txt' "rename out of PROTECTED caught"

# 4 non-ASCII file names
start U 1 "print x > own/bí.txt && git add . && $C u"
out=$(orch-verify $run U); assert_contains "$out" $'scope\tok' "non-ASCII path in OWNS ok"

# 2 read-only worker that edits the user's checkout
start Q 0 "print hacked >> README.md" $'OWNS: -\nCHECK: true'
out=$(orch-verify $run Q); assert_eq 1 $? "read-only edit -> FAIL"
assert_contains "$out" $'commit\tFAIL' "read-only edit reported"
git -C $repo checkout -q -- README.md

# 5 last run still running -> FAIL, not the stale previous run
start S 1 "print x > own/s.txt && git add . && $C s"
print -r -- $'S\tstarted\t2' >> $run/events.tsv
out=$(orch-verify $run S); assert_contains "$out" $'exit\tFAIL\tlần 2 đang chạy' "stale run not used"

# 3 '!' and quotes in a resume message reach the worker intact
start P 1 "print x > own/p.txt && git add . && $C p"
orch-worker-resume $run P -- 'sửa !important: "x" $HOME `id` !!' >/dev/null; assert_eq 0 $? "resume with !"
wait_for $run/events.tsv $'^P\tfinished\t2' 15; assert_eq 0 $? "resume with ! actually ran"
assert_contains "$(tail -1 $FAKE_ARGS_LOG)" 'sửa !important: "x" $HOME `id` !!' "message intact"

# 7 --allow as last arg must not hang; empty role rejected
timeout 5 $BIN/orch-worker-resume $run P --allow >/dev/null 2>&1; c=$?
assert_eq 1 $c "dangling --allow -> 1 (not hang)"
print "OWNS: x" > $run/brief-E.md
orch-worker-start $run E "" 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "empty role rejected"

# 6 merge: CHECK that dirties wt-main is cleaned; non-conflict failure reported as FAILED
start M1 1 "print 1 > own/m1.txt && git add . && $C m1" $'OWNS: own/\nCHECK: print junk > own/keep.txt; print new > own/untracked.txt; true'
assert_eq $'MERGED\tM1' "$(orch-merge $run M1)" "merge M1"
assert_eq "" "$(git -C $run/wt-main status --porcelain)" "wt-main clean after CHECK dirtied it"
start M2 1 "print 2 > own/m2.txt && git add . && $C m2" $'OWNS: own/\nCHECK: true'
print block > $run/wt-main/own/m2.txt   # untracked file in the way
out=$(orch-merge $run M2); assert_eq 5 $? "blocked merge -> 5"
assert_contains "$out" $'FAILED\tM2' "blocked merge reported FAILED, not CONFLICT"
finish
