#!/bin/zsh
source ${0:A:h}/lib.sh
rex_cleanup_trap
source $BIN/_orch-common
export ORCH_RUNS=$(mk_tmp)/runs

assert_eq lam-auth "$(orch_slug 'Làm Auth')" "slug vi"
assert_eq dang-nhap-jwt "$(orch_slug '  Đăng nhập: JWT!! ')" "slug đ + punctuation"

# one orchestrator session plays the user's session; runs must not add sessions
osj=$(rex new orchtest-orch --json --cwd /tmp)
export ORCH_SESSION=$(print -r -- $osj | jq -r .session_id)
export REX_BLOCK=$(print -r -- $osj | jq -r '.initial_windows[0].block_ids[0]')
nsess() { rex ls --json | jq '[.sessions[] | select(.label|startswith("orchtest"))] | length'; }
ns0=$(nsess); nw0=$(rex window ls -s $ORCH_SESSION --json | jq '.windows | length')

repo=$(mk_repo)
run=$(orch-run-new $repo "orchtest Làm Auth"); code=$?
assert_eq 0 $code "exit 0"
assert_contains "$run" "/repo-$(date +%F)-orchtest-lam-auth" "run dir name"
assert_eq "$run" "$(cat $ORCH_RUNS/CURRENT.${REX_BLOCK#block:})" "CURRENT.<orchestrator block id>"
[[ ! -e $ORCH_RUNS/CURRENT ]]; assert_eq 0 $? "no shared CURRENT"
assert_eq $ORCH_SESSION "$(orch_env_get $run SESSION)" "SESSION = orchestrator session"
assert_eq $REX_BLOCK "$(orch_env_get $run ORCH_BLOCK)" "ORCH_BLOCK"
assert_eq "" "$(orch_env_get $run SHELL_BLOCK)" "no SHELL_BLOCK"
assert_eq "" "$(orch_env_get $run WINDOW)" "no WINDOW before first worker"
assert_eq $ns0 "$(nsess)" "no new session"
assert_eq $nw0 "$(rex window ls -s $ORCH_SESSION --json | jq '.windows | length')" "no new tab"
assert_eq orchtest-lam-auth "$(orch_env_get $run SLUG)" "SLUG"
assert_eq orch/orchtest-lam-auth/main "$(orch_env_get $run BRANCH)" "BRANCH"
assert_eq "$(git -C $repo rev-parse HEAD)" "$(orch_env_get $run BASE)" "BASE"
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

# outside Rex and without ORCH_SESSION: refuse, create nothing
n_before=$(ls $ORCH_RUNS | wc -l)
env -u ORCH_SESSION -u REX_BLOCK $BIN/orch-run-new $repo "orchtest nosession" >/dev/null 2>&1
assert_eq 1 $? "no session -> 1"
assert_eq $n_before "$(ls $ORCH_RUNS | wc -l)" "no session creates nothing"
assert_eq $ns0 "$(nsess)" "still no new session"
# two orchestrator sessions -> two separate pointers
osj2=$(rex new orchtest-orch2 --json --cwd /tmp)
sidB=$(print -r -- $osj2 | jq -r .session_id)
BLKB=$(print -r -- $osj2 | jq -r '.initial_windows[0].block_ids[0]')
runA2=$(orch-run-new $repo "orchtest ptr one")
runB=$(ORCH_SESSION=$sidB REX_BLOCK=$BLKB $BIN/orch-run-new $repo "orchtest ptr two")
assert_eq $runA2 "$(cat $ORCH_RUNS/CURRENT.${REX_BLOCK#block:})" "session 1 pointer"
assert_eq $runB "$(cat $ORCH_RUNS/CURRENT.${BLKB#block:})" "session 2 pointer"
assert_eq 2 "$(ls $ORCH_RUNS | grep -c '^CURRENT\.')" "two pointer files"
# a1: ORCH_SESSION that disagrees with the session holding the block -> refuse, create nothing
n_before=$(ls $ORCH_RUNS | wc -l)
err=$(ORCH_SESSION=$sidB $BIN/orch-run-new $repo "orchtest liar" 2>&1 >/dev/null); code=$?
assert_eq 1 $code "ORCH_SESSION mismatch -> 1"
assert_contains "$err" "refusing to pick one" "mismatch says why"
assert_eq $n_before "$(ls $ORCH_RUNS | wc -l)" "mismatch creates nothing"
# a1: session comes from the block, not from ORCH_SESSION: unset it and the block still decides
runD=$(env -u ORCH_SESSION $BIN/orch-run-new $repo "orchtest derived")
assert_eq $ORCH_SESSION "$(orch_env_get $runD SESSION)" "SESSION derived from REX_BLOCK"
finish
