#!/bin/zsh
source ${0:A:h}/lib.sh
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs
repo=$(mk_repo)
old=$(orch-run-new $repo "orchtest old run")
keep=$(orch-run-new $repo "orchtest keepme"); mv $keep ${keep:h}/keep-old; keep=${keep:h}/keep-old
new=$(orch-run-new $repo "orchtest new run")
print "OWNS: a" > $old/brief-A.md
orch-worker-start $old A r 0 0 0 1 >/dev/null
wait_for $old/events.tsv $'^A\tfinished' 15
old_sid=$(orch_env_get $old SESSION)
ago=$(date -v-10d +%Y%m%d%H%M)
find $old $keep -exec touch -h -t $ago {} + 2>/dev/null

out=$(orch-cleanup)
assert_eq $'REMOVED\t'"$old" "$out" "only old run removed"
[[ ! -e $old && -e $keep && -e $new ]]; assert_eq 0 $? "dirs"
assert_not_contains "$(git -C $repo worktree list)" "${old:t}" "old worktrees pruned"
assert_contains "$(git -C $repo branch --list 'orch/*')" "orchtest-old-run/A" "branches kept"
assert_eq "" "$(rex ls --json | jq -r --arg s $old_sid '.sessions[] | select(.session_id==$s) | .label')" "old session killed"
finish
