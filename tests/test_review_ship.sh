#!/bin/zsh
source ${0:A:h}/lib.sh
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
tmp=$(mk_tmp)
repo=$(mk_repo)
origin=$(mk_tmp)/origin.git
git init -q --bare $origin && git -C $repo remote add origin $origin
run=$(orch-run-new $repo "orchtest review")
slug=$(orch_env_get $run SLUG)
C=(git -c user.name=w -c user.email=w@w)
print feature > $run/wt-main/feature && git -C $run/wt-main add . && $C -C $run/wt-main commit -qm feature
head=$(git -C $run/wt-main rev-parse HEAD)

# fake gh: logs argv; behaviour set by the content of $tmp/gh.mode
export ORCH_GH=$tmp/gh
cat > $ORCH_GH <<GH
#!/bin/zsh
print -r -- "\$*" >> $tmp/gh.log
mode=\$(cat $tmp/gh.mode 2>/dev/null)
[[ \$mode == fail ]] && { print -u2 "gh: boom"; exit 1; }
[[ \$mode == exists ]] && { print -u2 "a pull request already exists:"; print -u2 "https://example.test/pr/1"; exit 1; }
print https://example.test/pr/1
GH
chmod +x $ORCH_GH
remote_sha() { git -C $origin rev-parse -q --verify refs/heads/orch/$slug 2>/dev/null; }
has_verdict() { [[ -f $run/verdict ]] && print yes || print no; }

# review <plan body>: start a reviewer, wait for it, set W and block
review() {
  print -r -- $1 > $tmp/plan
  block=$(FAKE_PLAN=$tmp/plan FAKE_ARGS_LOG=$tmp/args orch-review $run) || return 1
  W=$(awk -F'\t' '$3=="reviewer"{w=$1} END{print w}' $run/workers.tsv)
  wait_for $run/events.tsv "^$W"$'\tfinished' 20
}
PASS_PLAN=$'FAKE_RESULT="STATUS: done\nVERDICT: PASS"'

out=$(orch-review $run 2>&1); assert_eq 1 $? "no review.md -> error"
assert_contains "$out" "review.md" "says what is missing"
out=$(orch-ship $run); assert_eq 6 $? "ship without verdict refused"
assert_contains "$out" $'REFUSED\t' "REFUSED line"
orch-review $run --collect >/dev/null 2>&1; assert_eq 2 $? "collect without reviewer -> 2"
print "REQUEST-MARKER: add feature" > $run/review.md

# budget cap applies to the reviewer; a refused start leaves nothing behind
ORCH_MAX_BUDGET=1 orch-review $run >/dev/null 2>&1; assert_eq 1 $? "budget cap applies"
assert_eq "" "$(print -rl -- $run/brief-R*(N) $run/wt-R*(N) $run/R*.sha(N))" "refused start leaves nothing"

# FAIL verdict
review $'FAKE_RESULT="STATUS: done\nVERDICT: FAIL"'
assert_contains "$block" "block:" "prints block id"
assert_eq R1 $W "first reviewer is R1"
assert_eq sonnet $(orch_worker_field $run R1 4) "reviewer is sonnet"
assert_eq - $(orch_worker_field $run R1 10) "no merge worktree"
assert_eq $head $(git -C $run/wt-R1 rev-parse HEAD) "worktree at run HEAD"
assert_eq "" "$(git -C $run/wt-R1 branch --show-current)" "detached"
assert_contains "$(<$run/brief-R1.md)" "REQUEST-MARKER" "brief carries review.md"
assert_contains "$(<$tmp/args)" "independent reviewer" "reviewer prompt"
out=$(orch-review $run --collect); assert_eq 1 $? "FAIL -> exit 1"
assert_eq $'FAIL\t'$head "$out" "FAIL line"
assert_eq $'FAIL\t'$head "$(<$run/verdict)" "verdict file"
out=$(orch-ship $run); assert_eq 6 $? "ship on FAIL refused"
assert_eq $'SKIP\tR1' "$(orch-merge $run R1)" "orch-merge skips reviewer"

# no VERDICT / template line only
review 'FAKE_RESULT="VERDICT: PASS or FAIL"'
assert_eq R2 $W "second reviewer is R2"
assert_eq no $(has_verdict) "new review drops old verdict"
orch-review $run --collect >/dev/null 2>&1; assert_eq 2 $? "no VERDICT -> 2"

# failed run with a PASS text
review "$PASS_PLAN; FAKE_SUBTYPE=error_max_turns FAKE_EXIT=1"
orch-review $run --collect >/dev/null 2>&1; assert_eq 2 $? "failed run -> 2"

# reviewer changes a tracked file / commits
review "print hacked >> feature; $PASS_PLAN"
orch-review $run --collect >/dev/null 2>&1; assert_eq 2 $? "tracked file edited -> 2"
review "git -c user.name=r -c user.email=r@r commit -q --allow-empty -m x; $PASS_PLAN"
orch-review $run --collect >/dev/null 2>&1; assert_eq 2 $? "reviewer commit -> 2"
assert_eq no $(has_verdict) "no verdict written"

# still running
print -r -- "sleep 3; $PASS_PLAN" > $tmp/plan
FAKE_PLAN=$tmp/plan orch-review $run >/dev/null
orch-review $run --collect >/dev/null 2>&1; assert_eq 2 $? "unfinished -> 2"
wait_for $run/events.tsv $'^R6\tfinished' 20

# PASS, temp files allowed
review "print tmp > scratch.txt; $PASS_PLAN"
out=$(orch-review $run --collect); assert_eq 0 $? "PASS -> exit 0"
assert_eq $'PASS\t'$head "$out" "PASS line"
assert_eq "" "$(remote_sha)" "nothing pushed before ship"

# run branch moved after review
$C -C $run/wt-main commit -q --allow-empty -m later
out=$(orch-ship $run); assert_eq 6 $? "stale sha refused"
assert_eq "" "$(remote_sha)" "stale: nothing pushed"
git -C $run/wt-main reset -q --hard $head

print fail > $tmp/gh.mode
out=$(orch-ship $run); assert_eq 6 $? "gh failure -> 6"
: > $tmp/gh.mode
git -C $repo config push.followTags true
git -C $repo -c user.name=t -c user.email=t@t tag -a -m v v9 $head
out=$(orch-ship $run); assert_eq 0 $? "ship ok"
assert_eq https://example.test/pr/1 "$out" "prints URL"
assert_eq $head "$(remote_sha)" "pushed as orch/<slug>"
assert_eq "" "$(git -C $origin tag)" "no tag pushed"
assert_contains "$(tail -1 $tmp/gh.log)" "pr create --head orch/$slug" "gh pr create"
assert_not_contains "$(<$tmp/gh.log)" "pr merge" "never merges"
print exists > $tmp/gh.mode
out=$(orch-ship $run); assert_eq 0 $? "ship again ok"
assert_eq https://example.test/pr/1 "$out" "existing PR URL"

# remote diverged: never forced
other=$($C -C $repo commit-tree -m other "$head^{tree}")
git -C $repo push -q -f origin ${other}:refs/heads/orch/$slug
out=$(orch-ship $run); assert_eq 6 $? "diverged remote refused"
assert_eq $other "$(remote_sha)" "remote not overwritten"
finish
