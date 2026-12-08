#!/bin/zsh
source ${0:A:h}/lib.sh
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
tmp=$(mk_tmp)
export FAKE_ARGS_LOG=$tmp/args
# fake worker work: create and commit a.txt in its cwd
cat > $tmp/plan <<'EOF'
print a > a.txt && git add a.txt && git -c user.name=w -c user.email=w@w commit -qm "feat: a"
FAKE_RESULT=$'STATUS: done\nSUMMARY: made a\nDECISIONS:\nTEST: true -> exit 0\nCOMMIT: x\n---\ndetail'
EOF
export FAKE_PLAN=$tmp/plan

repo=$(cd $(mk_repo) && pwd -P)
run=$(orch-run-new $repo "orchtest worker")
sid=$(orch_env_get $run SESSION); slug=$(orch_env_get $run SLUG)
print "OWNS: a.txt" > $run/brief-A.md
print "OWNS: -" > $run/brief-B.md

orch-worker-start $run A schema 1 1 1 1 >/dev/null; assert_eq 0 $? "start A"
row=$(awk -F'\t' '$1=="A"' $run/workers.tsv)
assert_eq $'sonnet\tlow\tauto\t30\t2' "$(print -r -- $row | cut -f4-8)" "A score row"
assert_eq "${run:A}/wt-A" "$(print -r -- $row | cut -f9)" "A cwd = worktree"
blockA=$(print -r -- $row | cut -f2)
assert_contains "$blockA" "block:" "A block recorded"
assert_eq A-schema "$(rex block ls -s $sid --json | jq -r --arg b $blockA '.. | objects | select(.block_id? == $b) | .label' | head -1)" "pane label"

wait_for $run/events.tsv $'A\tfinished' 15; assert_eq 0 $? "A finished event"
assert_contains "$(cat $run/events.tsv)" $'A\tstarted\t1' "started event"
assert_contains "$(cat $run/events.tsv)" $'A\tfinished\t1\tsuccess\texit=0\tdenials=0' "finished event"
assert_eq "STATUS: done" "$(head -1 $run/result-A.md)" "result file"
assert_eq $'A\t1\tsonnet\tlow\tsuccess\t0\t3\t1234\t0.01\t10\t20\t300\t400' "$(awk -F'\t' '$1=="A"' $run/metrics.tsv | cut -f1-13)" "metrics row"
[[ -s $run/A.1.jsonl ]]; assert_eq 0 $? "jsonl kept"
args=$(grep -- "-p" $FAKE_ARGS_LOG | head -1)
assert_contains "$args" $'--max-turns\t30' "max-turns passed"
assert_contains "$args" $'--max-budget-usd\t2' "budget passed"
assert_contains "$args" $'--permission-prompts\tnone' "prompts none"
assert_contains "$args" $'--permission-mode\tauto' "perm auto"
assert_not_contains "$args" "--worktree" "no --worktree"
assert_eq orch/$slug/A "$(git -C $run/wt-A branch --show-current)" "A branch"
assert_eq "feat: a" "$(git -C $run/wt-A log -1 --format=%s)" "A commit in worktree"
assert_contains "$(cat $run/log.md)" "1/1/1/1" "score logged"

orch-worker-start $run B read 0 0 0 0 >/dev/null; assert_eq 0 $? "start B"
assert_eq "-" "$(orch_worker_field $run B 10)" "B no worktree"
assert_eq "$repo" "$(orch_worker_field $run B 9)" "B cwd = project"
[[ ! -e $run/wt-B ]]; assert_eq 0 $? "no wt-B"

orch-worker-start $run C x 0 0 0 2 >/dev/null 2>&1; assert_eq 1 $? "no brief -> 1"
print "OWNS: c" > $run/brief-C.md
FAKE_PLAN= orch-worker-start $run C x 0 0 0 2 >/dev/null; assert_eq manual "$(orch_worker_field $run C 6)" "C manual"
orch-worker-start $run C x 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "duplicate W -> 1"
wait_for $run/events.tsv $'C\tfinished' 15

# anchor dead (SHELL_BLOCK gone, no live worker block) -> new anchor pane, worker still opens
run2=$(orch-run-new $repo "orchtest dead anchor")
sid2=$(orch_env_get $run2 SESSION); slug2=$(orch_env_get $run2 SLUG)
print "OWNS: a.txt" > $run2/brief-A.md
sed -i '' 's|^SHELL_BLOCK=.*|SHELL_BLOCK=block:deadbeef|' $run2/run.env
orch-worker-start $run2 A schema 1 1 1 1 >/dev/null 2>&1; assert_eq 0 $? "dead anchor -> start ok"
nb=$(orch_env_get $run2 SHELL_BLOCK)
assert_contains "$nb" "block:" "SHELL_BLOCK replaced"
assert_not_contains "$nb" deadbeef "SHELL_BLOCK not the dead one"
assert_contains "$(orch_worker_field $run2 A 2)" "block:" "A block recorded (dead anchor)"
wait_for $run2/events.tsv $'A\tfinished' 15

# rex run fails -> only this call's leftovers removed, retry works
run3=$(orch-run-new $repo "orchtest rollback")
sid3=$(orch_env_get $run3 SESSION); slug3=$(orch_env_get $run3 SLUG)
print "OWNS: a.txt" > $run3/brief-A.md; print "OWNS: -" > $run3/brief-B.md
realrex=$(command -v rex); shim=$(mk_tmp)
print -r -- '#!/bin/sh
[ "$1" = run ] && [ -n "$FAIL_RUN" ] && [ -z "$_N" ] && { for a; do [ "$a" = -b ] && exit 1; done; }
exec '$realrex' "$@"' > $shim/rex; chmod +x $shim/rex
FAIL_RUN=1 PATH=$shim:$PATH orch-worker-start $run3 A schema 1 1 1 1 >/dev/null 2>&1; assert_eq 1 $? "rex run fails -> 1"
[[ ! -e $run3/wt-A ]]; assert_eq 0 $? "wt-A removed"
git -C $repo show-ref --quiet refs/heads/orch/$slug3/A; assert_eq 1 $? "branch removed"
assert_eq "" "$(cat $run3/workers.tsv)" "workers.tsv row removed"
FAIL_RUN=1 PATH=$shim:$PATH orch-worker-start $run3 B read 0 0 0 0 >/dev/null 2>&1; assert_eq 1 $? "read-only rex run fails -> 1"
[[ ! -e $run3/B.pre ]]; assert_eq 0 $? "B.pre removed"
assert_eq "" "$(cat $run3/workers.tsv)" "workers.tsv empty after B"
orch-worker-start $run3 A schema 1 1 1 1 >/dev/null 2>&1; assert_eq 0 $? "retry A ok"
wait_for $run3/events.tsv $'A\tfinished' 15
finish
