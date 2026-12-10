#!/bin/zsh
# orch-stage and the staging gate of orch-ship. Needs no Rex: the run dir is built by hand.
source ${0:A:h}/lib.sh
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
repo=$(mk_repo)
print 'dep/' > $repo/.gitignore; print v1 > $repo/app.txt
git -C $repo add . && git -C $repo commit -qm app
mkdir $repo/dep; print lib > $repo/dep/lib.txt
run=$(mk_tmp)/run; mkdir -p $run; run=${run:A}
base=$(git -C $repo rev-parse HEAD)
print -r -- "PROJECT=$repo"$'\n'"SLUG=s"$'\n'"BRANCH=orch/s/main"$'\n'"BASE=$base" > $run/run.env
git -C $repo worktree add -q -b orch/s/main $run/wt-main $base
head=$base

out=$(orch-stage $run 2>/dev/null); assert_eq 2 $? "no stage.md: exit 2"
print "LINK: dep" > $run/stage.md
out=$(orch-stage $run 2>/dev/null); assert_eq 2 $? "no STAGE line: exit 2"
[[ ! -e $run/staged ]]; assert_eq 0 $? "no staged file"

print -r -- "LINK: dep
STAGE: test -f app.txt && test ! -e untracked.txt
STAGE: grep -q lib dep/lib.txt # smoke
STAGE: echo built > build.out" > $run/stage.md
print junk > $run/wt-main/untracked.txt
out=$(orch-stage $run); assert_eq 0 $? "pass: exit 0"
assert_contains "$out" $'PASS\t'$head "pass line"
assert_contains "$out" $'WORKTREE\t'$run/wt-stage "worktree path printed"
assert_eq $'PASS\t'$head "$(cat $run/staged)" "staged file"
[[ -f $run/wt-stage/build.out ]]; assert_eq 0 $? "worktree kept"
assert_contains "$(cat $run/stage.log)" "grep -q lib" "log written"

# leftovers of the earlier run cannot make it pass
print "STAGE: test -f build.out" > $run/stage.md
out=$(orch-stage $run 2>/dev/null); assert_eq 1 $? "worktree is recreated: exit 1"
assert_eq $'FAIL\t'$head "$(cat $run/staged)" "staged FAIL"
[[ -f $repo/dep/lib.txt ]]; assert_eq 0 $? "linked target survives recreation"

print -r -- "STAGE: false
STAGE: touch $run/second-ran" > $run/stage.md
orch-stage $run >/dev/null 2>&1; assert_eq 1 $? "first failure: exit 1"
[[ ! -e $run/second-ran ]]; assert_eq 0 $? "stops at first failure"

print "STAGE: sleep 20" > $run/stage.md
t0=$SECONDS
err=$(ORCH_STAGE_TIMEOUT=1 $BIN/orch-stage $run 2>&1); assert_eq 1 $? "timeout: exit 1"
assert_contains "$err" "timed out" "timeout reported"
(( SECONDS - t0 < 15 )); assert_eq 0 $? "timeout enforced"

print "LINK: ../x"$'\n'"STAGE: true" > $run/stage.md
orch-stage $run >/dev/null 2>&1; assert_eq 1 $? "LINK outside the project refused"

# ship gate
origin=$(mk_tmp)/origin.git; git init -q --bare $origin; git -C $repo remote add origin $origin
gh=$(mk_tmp)/gh; print -r -- $'#!/bin/sh\necho https://example.test/pr/1' > $gh; chmod +x $gh
export ORCH_GH=$gh
print -r -- $'PASS\t'$head > $run/verdict
print "STAGE: true" > $run/stage.md
rm -f $run/staged
out=$(orch-ship $run); assert_eq 6 $? "not staged: refused"
assert_contains "$out" "not staged" "reason: not staged"
print -r -- $'FAIL\t'$head > $run/staged
out=$(orch-ship $run); assert_eq 6 $? "FAIL: refused"
print -r -- $'PASS\t0000000000000000000000000000000000000000' > $run/staged
out=$(orch-ship $run); assert_eq 6 $? "other commit: refused"
assert_eq "" "$(git -C $origin for-each-ref)" "nothing pushed while refused"
orch-stage $run >/dev/null
assert_eq https://example.test/pr/1 "$(orch-ship $run)" "staged PASS: shipped"
rm -f $run/staged $run/stage.md
assert_eq https://example.test/pr/1 "$(orch-ship $run)" "without stage.md: unchanged"
finish
