#!/bin/zsh
source ${0:A:h}/lib.sh
rex_cleanup_trap
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs

assert_eq lam-auth "$(orch_slug 'Làm Auth')" "slug vi"
assert_eq dang-nhap-jwt "$(orch_slug '  Đăng nhập: JWT!! ')" "slug đ + punctuation"

repo=$(mk_repo)
run=$(orch-run-new $repo "orchtest Làm Auth"); code=$?
assert_eq 0 $code "exit 0"
assert_contains "$run" "/repo-$(date +%F)-orchtest-lam-auth" "run dir name"
assert_eq "$run" "$(cat $ORCH_RUNS/CURRENT)" "CURRENT"
sid=$(orch_env_get $run SESSION)
assert_eq orchtest-lam-auth "$(rex ls --json | jq -r --arg s $sid '.sessions[] | select(.session_id==$s) | .label')" "session label"
assert_eq orchtest-lam-auth "$(orch_env_get $run SLUG)" "SLUG"
assert_eq orch/orchtest-lam-auth/main "$(orch_env_get $run BRANCH)" "BRANCH"
assert_eq "$(git -C $repo rev-parse HEAD)" "$(orch_env_get $run BASE)" "BASE"
assert_contains "$(orch_env_get $run SHELL_BLOCK)" "block:" "SHELL_BLOCK"
assert_eq 1 "$(rex block ls -s $sid --json | jq --arg b "$(orch_env_get $run SHELL_BLOCK)" '[.. | objects | select(.block_id? == $b)] | length')" "SHELL_BLOCK exists in session"
assert_eq orch/orchtest-lam-auth/main "$(git -C $run/wt-main branch --show-current)" "wt-main on run branch"
for f in map.md log.md workers.tsv events.tsv metrics.tsv; do [[ -f $run/$f ]]; assert_eq 0 $? "has $f"; done
assert_contains "$(cat $run/map.md)" "## @cơ chế" "map skeleton"
assert_contains "$(head -1 $run/metrics.tsv)" $'W\trun\tmodel' "metrics header"

orch-run-new $repo "orchtest Làm Auth" >/dev/null 2>&1
assert_eq 1 $? "same title twice -> 1"

repo2=$(mk_repo); print change >> $repo2/README.md
n_before=$(ls $ORCH_RUNS | wc -l)
orch-run-new $repo2 "orchtest dirty" >/dev/null 2>&1
assert_eq 1 $? "dirty repo -> 1"
assert_eq $n_before "$(ls $ORCH_RUNS | wc -l)" "dirty repo creates nothing"

orch-run-new /tmp "orchtest notgit" >/dev/null 2>&1
assert_eq 1 $? "not a git repo -> 1"
finish
