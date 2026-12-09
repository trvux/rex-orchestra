#!/bin/zsh
source ${0:A:h}/lib.sh
export ORCH_TEST_NOGATE=1 # old tests predate the verify gate
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
tmp=$(mk_tmp)
repo=$(mk_repo)
print base > $repo/shared.txt; git -C $repo add . && git -C $repo -c user.name=t -c user.email=t@t commit -qm shared
run=$(orch-run-new $repo "orchtest merge")
C='git -c user.name=w -c user.email=w@w commit -qm'
start() { # W plan-body CHECK
  print -r -- $2 > $tmp/plan-$1
  printf 'OWNS: %s\nCHECK: %s\n' "$1.txt shared.txt" "$3" > $run/brief-$1.md
  FAKE_PLAN=$tmp/plan-$1 orch-worker-start $run $1 r 1 1 0 1 >/dev/null
  wait_for $run/events.tsv "^$1"$'\tfinished' 15
}
start A "print a > A.txt && git add . && $C a" "test -f A.txt"
start B "print b > B.txt && git add . && $C b" "test -f B.txt"
start X "print x > shared.txt && git add . && $C x" "true"
start Y "print y > shared.txt && git add . && $C y" "true"
start K "rm A.txt 2>/dev/null; print k > K.txt && git add -A . && $C k" "true"

assert_eq $'MERGED\tA' "$(orch-merge $run A)" "merge A"
assert_eq $'MERGED\tB' "$(orch-merge $run B)" "merge B"
[[ -f $run/wt-main/A.txt && -f $run/wt-main/B.txt ]]; assert_eq 0 $? "both files in wt-main"

assert_eq $'MERGED\tX' "$(orch-merge $run X)" "merge X"
out=$(orch-merge $run Y); code=$?
assert_eq 2 $code "conflict exit 2"
assert_eq $'CONFLICT\tY\tshared.txt' "$out" "conflict line"
assert_eq "" "$(git -C $run/wt-main status --porcelain)" "wt-main clean after conflict"

# K's branch was cut before A merged, but A.txt does not exist there; make K actually delete A.txt:
# rebuild K on top of current main so its commit removes A.txt
git -C $run/wt-K reset -q --hard orch/$(orch_env_get $run SLUG)/main
rm $run/wt-K/A.txt && git -C $run/wt-K -c user.name=w -c user.email=w@w commit -qam "k deletes A"
head_before=$(git -C $run/wt-main rev-parse HEAD)
out=$(orch-merge $run K); code=$?
assert_eq 4 $code "broke exit 4"
assert_eq $'BROKE\tK\tA' "$out" "broke line names A"
assert_eq $head_before "$(git -C $run/wt-main rev-parse HEAD)" "broken merge rolled back"
assert_eq $'A\nB\nX' "$(cat $run/merged.txt)" "merged.txt"

# e1: re-merge after a worker is resumed
head_before=$(git -C $run/wt-main rev-parse HEAD)
assert_eq $'UP-TO-DATE\tB' "$(orch-merge $run B)" "re-merge without new commits"
assert_eq $head_before "$(git -C $run/wt-main rev-parse HEAD)" "up-to-date leaves HEAD"
print b2 > $run/wt-B/B2.txt && git -C $run/wt-B add . && git -C $run/wt-B -c user.name=w -c user.email=w@w commit -qm b2
assert_eq $'MERGED\tB' "$(orch-merge $run B)" "re-merge with new commit"
[[ -f $run/wt-main/B2.txt ]]; assert_eq 0 $? "new commit in wt-main"
assert_eq 1 "$(grep -cx B $run/merged.txt)" "merged.txt has one B"
head_before=$(git -C $run/wt-main rev-parse HEAD)
git -C $run/wt-B rm -q B.txt && git -C $run/wt-B -c user.name=w -c user.email=w@w commit -qm "b breaks check"
out=$(orch-merge $run B); code=$?
assert_eq 4 $code "new commit breaks CHECK exit 4"
assert_eq $'BROKE\tB\tB' "$out" "broke line"
assert_eq $head_before "$(git -C $run/wt-main rev-parse HEAD)" "rolled back"

print "OWNS: -" > $run/brief-R.md
FAKE_PLAN= orch-worker-start $run R r 0 0 0 0 >/dev/null
assert_eq $'SKIP\tR' "$(orch-merge $run R)" "read-only skip"
assert_contains "$(cat $run/log.md)" "merge A" "merge logged"

# gate: unverified -> REFUSED 6; verified but no new commits -> REFUSED 6
unset ORCH_TEST_NOGATE
start G "print g > G.txt && git add . && $C g" "test -f G.txt"
out=$(orch-merge $run G); code=$?
assert_eq 6 $code "unverified exit 6"
assert_eq $'REFUSED\tG\tchưa verify đạt' "$out" "unverified line"
print G > $run/verified.txt
git -C $run/wt-main merge -q --ff-only orch/$(orch_env_get $run SLUG)/G 2>/dev/null || git -C $run/wt-main -c user.name=t -c user.email=t@t merge -q -m pre orch/$(orch_env_get $run SLUG)/G
out=$(orch-merge $run G); code=$?
assert_eq 6 $code "no new commits exit 6"
assert_eq $'REFUSED\tG\tkhông có commit mới' "$out" "no-commit line"
finish
