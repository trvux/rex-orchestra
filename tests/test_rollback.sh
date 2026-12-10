#!/bin/zsh
# orch-rollback. Needs no Rex: run dirs are built by hand, workers are plain branches merged by orch-merge.
source ${0:A:h}/lib.sh
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
tmp=$(mk_tmp); tmp=${tmp:A}
repo=$(mk_repo)
print base > $repo/shared.txt; git -C $repo add . && git -C $repo commit -qm shared
base=$(git -C $repo rev-parse HEAD)
run=$tmp/run; mkdir -p $run
print -r -- "PROJECT=$repo"$'\n'"SLUG=s"$'\n'"BRANCH=orch/s/main"$'\n'"BASE=$base" > $run/run.env
git -C $repo worktree add -q -b orch/s/main $run/wt-main $base
main=$run/wt-main
: > $run/workers.tsv; : > $run/events.tsv; : > $run/metrics.tsv
worker() { # W CHECK command-in-worktree
  git -C $repo worktree add -q -b orch/s/$1 $run/wt-$1 orch/s/main
  (cd $run/wt-$1 && eval $3 && git add -A . && git commit -qm $1)
  print -r -- "$1"$'\t-\tr\tm\te\tp\t1\t1\t'"$run/wt-$1"$'\t'"$run/wt-$1"$'\t1' >> $run/workers.tsv
  print -r -- "CHECK: $2" > $run/brief-$1.md
  print $1 >> $run/verified.txt
  orch-merge $run $1 >/dev/null
}
head_of() { git -C $main rev-parse HEAD; }

worker A "test -f A.txt" "print a > A.txt"
worker B "test -f A.txt && test -f B.txt" "print b > B.txt"   # depends on A
worker C "test -f C.txt" "print c > C.txt && print c > shared.txt"
worker D "true" "print d > shared.txt"                        # builds on C's line
assert_eq $'A\nB\nC\nD' "$(cat $run/merged.txt)" "setup: all merged"

h=$(head_of)
out=$(orch-rollback $run A); assert_eq 4 $? "broke: exit 4"
assert_eq $'BROKE\tA\tB' "$out" "broke names B"
assert_eq $h $(head_of) "broke: HEAD restored"
assert_eq "" "$(git -C $main status --porcelain)" "broke: clean"
assert_eq $'A\nB\nC\nD' "$(cat $run/merged.txt)" "broke: merged.txt unchanged"

out=$(orch-rollback $run C); assert_eq 2 $? "conflict: exit 2"
assert_eq $'CONFLICT\tC\tshared.txt' "$out" "conflict line"
assert_eq $h $(head_of) "conflict: HEAD restored"
assert_eq "" "$(git -C $main status --porcelain)" "conflict: clean"
[[ ! -e $run/rollback.pending ]]; assert_eq 0 $? "conflict: no pending"

print junk > $main/junk.txt
orch-rollback $run B >/dev/null 2>&1; assert_eq 1 $? "untracked file in wt-main: error"
[[ -f $main/junk.txt ]]; assert_eq 0 $? "untracked file kept"
rm $main/junk.txt

print v > $run/verdict; print s > $run/staged
assert_eq $'ROLLEDBACK\tB' "$(orch-rollback $run B)" "rollback B"
[[ ! -e $main/B.txt && -f $main/A.txt ]]; assert_eq 0 $? "B gone, A stays"
git -C $main merge-base --is-ancestor $h HEAD; assert_eq 0 $? "history not rewritten"
assert_eq $'A\nC\nD' "$(cat $run/merged.txt)" "B out of merged.txt"
assert_eq $'A\nC\nD' "$(cat $run/verified.txt)" "B out of verified.txt"
[[ ! -e $run/verdict && ! -e $run/staged ]]; assert_eq 0 $? "verdict and staged dropped"
h=$(head_of)
assert_eq $'NOT-MERGED\tB' "$(orch-rollback $run B)" "second call: nothing to do"
assert_eq $h $(head_of) "second call leaves HEAD"
assert_eq $'ROLLEDBACK\tA' "$(orch-rollback $run A)" "A can go once B is out"
orch-rollback $run nobody >/dev/null 2>&1; assert_eq 1 $? "unknown worker: error"

# two merges of one worker (resumed): both are reverted
worker E "test -f E1.txt" "print 1 > E1.txt"
print 2 > $run/wt-E/E2.txt; git -C $run/wt-E add . && git -C $run/wt-E commit -qm e2
orch-merge $run E >/dev/null
assert_eq $'ROLLEDBACK\tE' "$(orch-rollback $run E)" "rollback of two merges"
[[ ! -e $main/E1.txt && ! -e $main/E2.txt ]]; assert_eq 0 $? "both merges reverted"

# interrupted while CHECK sleeps
worker S "test ! -f $tmp/slow || { touch $tmp/in-check; sleep 31.7; }" "print s > S.txt"
worker T "true" "print t > T.txt"
touch $tmp/slow
h=$(head_of)
$BIN/orch-rollback $run T >/dev/null 2>&1 &
rpid=$!
i=0; while [[ ! -f $tmp/in-check ]] && (( i++ < 150 )); do sleep 0.1; done
kill -TERM $rpid; wait $rpid; assert_eq 143 $? "TERM: exit code"
assert_eq $h $(head_of) "TERM: revert undone"
[[ ! -e $run/rollback.pending ]]; assert_eq 0 $? "TERM: no pending"
rm $tmp/slow

# left over by a SIGKILL: pending + revert commit -> undone, then done again
m=$(git -C $main log -1 --format=%H --grep='^orch: merge T$')
git -C $main revert -n -m 1 $m && git -C $main commit -qm 'Revert "orch: merge T"' -m "This reverts commit $m."
print -r -- $'T\t'$h > $run/rollback.pending
assert_eq $'ROLLEDBACK\tT' "$(orch-rollback $run T 2>/dev/null)" "leftover pending: done again"
assert_eq $h "$(git -C $main rev-parse HEAD^)" "leftover pending: one revert on top"

# --shipped
export ORCH_GH=$tmp/gh
fake_gh() { print -r -- "#!/bin/sh"$'\n'"echo '{\"state\":\"$1\",\"mergeCommit\":{\"oid\":\"$2\"}}'" > $ORCH_GH; chmod +x $ORCH_GH; }
# shipped_case <merge|squash>: origin where the run's PR was merged that way; sets $project $srun $oid
shipped_case() {
  local d=$(mk_tmp) other
  d=${d:A}; project=$(mk_repo); srun=$d/run; mkdir -p $srun
  git clone -q --bare $project $d/origin.git
  git -C $project remote add origin $d/origin.git
  local from=$(git -C $project rev-parse HEAD)
  print -r -- "PROJECT=$project"$'\n'"SLUG=s"$'\n'"BRANCH=orch/s/main"$'\n'"BASE=$from" > $srun/run.env
  other=$d/other; git clone -q $d/origin.git $other
  git -C $other checkout -q -b feature
  print f > $other/feature.txt; git -C $other add . && git -C $other commit -qm feature
  git -C $other checkout -q main
  if [[ $1 == merge ]]; then git -C $other merge -q --no-ff -m "Merge PR" feature
  else git -C $other merge -q --squash feature >/dev/null && git -C $other commit -qm "s (#1)"; fi
  oid=$(git -C $other rev-parse HEAD)
  git -C $other push -q origin main
}
for how in merge squash; do
  shipped_case $how
  fake_gh MERGED $oid
  print dirty > $project/dirty.txt
  before="$(git -C $project rev-parse HEAD) $(git -C $project branch --show-current) $(git -C $project status --porcelain)"
  refs=$(git -C ${srun:h}/origin.git for-each-ref)
  out=$(orch-rollback $srun --shipped); assert_eq 0 $? "$how: exit 0"
  assert_contains "$out" $'REVERTED\trevert/s\t'$srun/wt-revert "$how: result line"
  assert_contains "$out" "push origin revert/s" "$how: push command printed"
  assert_contains "$out" "gh pr create" "$how: PR command printed"
  assert_eq $oid "$(git -C $project rev-parse revert/s^)" "$how: branch from fetched default"
  assert_eq README.md "$(git -C $project ls-tree --name-only revert/s)" "$how: feature reverted"
  assert_eq "$before" "$(git -C $project rev-parse HEAD) $(git -C $project branch --show-current) $(git -C $project status --porcelain)" "$how: checkout untouched"
  assert_eq "$refs" "$(git -C ${srun:h}/origin.git for-each-ref)" "$how: nothing pushed"
  tip=$(git -C $project rev-parse revert/s)
  orch-rollback $srun --shipped >/dev/null; assert_eq 0 $? "$how: re-run ok"
  assert_eq $tip "$(git -C $project rev-parse revert/s)" "$how: re-run keeps the branch"
done

shipped_case squash
fake_gh OPEN $oid
out=$(orch-rollback $srun --shipped); assert_eq 6 $? "open PR: refused"
fake_gh MERGED $oid
git -C $project remote set-url origin $tmp/nowhere.git
orch-rollback $srun --shipped >/dev/null 2>&1; assert_eq 1 $? "failing fetch: error"
git -C $project rev-parse --verify -q revert/s >/dev/null; assert_eq 1 $? "failing fetch: no branch made"
# orch-status after a rollback: A is shown as rolled back, not as waiting for verify
repo=$(mk_repo); base=$(git -C $repo rev-parse HEAD)
run=$tmp/run-status; mkdir -p $run; main=$run/wt-main
print -r -- "PROJECT=$repo"$'\n'"SLUG=t"$'\n'"BRANCH=orch/t/main"$'\n'"BASE=$base" > $run/run.env
git -C $repo worktree add -q -b orch/t/main $main $base
: > $run/workers.tsv; : > $run/events.tsv
for W in A B; do
  git -C $repo worktree add -q -b orch/t/$W $run/wt-$W orch/t/main
  print $W > $run/wt-$W/$W.txt; git -C $run/wt-$W add . && git -C $run/wt-$W commit -qm $W
  print -r -- "$W"$'\t-\tr\tm\te\tp\t1\t1\t'"$run/wt-$W"$'\t'"$run/wt-$W"$'\t1' >> $run/workers.tsv
  print -r -- "$W"$'\tstarted\t1\n'"$W"$'\tfinished\t1\tsuccess' >> $run/events.tsv
  print -r -- "CHECK: true" > $run/brief-$W.md
  print $W >> $run/verified.txt
  orch-merge $run $W >/dev/null
done
row() { orch-status $run | grep "^$1 " | tr -s ' '; }
next_line() { orch-status $run | grep '^next:'; }
orch-rollback $run A >/dev/null
assert_contains "$(row A)" "rolled back" "status: A rolled back"
assert_eq "next: write $run/review.md, then orch-review $run" "$(next_line)" "status: moves on past A"
# resumed, no new commit yet: the new turn is judged like any other
cp $run/events.tsv $tmp/events.keep
print -r -- $'A\tstarted\t2\nA\tfinished\t2\tlimit' >> $run/events.tsv
assert_contains "$(next_line)" "A is out of quota" "status: resumed A is not hidden"
cp $tmp/events.keep $run/events.tsv
print more > $run/wt-A/more.txt; git -C $run/wt-A add . && git -C $run/wt-A commit -qm more
assert_contains "$(row A)" "finished success" "status: new commits make A a normal worker"
assert_eq "next: orch-verify $run A" "$(next_line)" "status: verify A again"

finish
