#!/bin/zsh
source ${0:A:h}/lib.sh
export ORCH_RUNS=$(mk_tmp)/runs
json=$(rex new $T_PREFIX-layout --json --cwd /tmp)
sid=$(print -r -- $json | jq -r .session_id)
blk=$(print -r -- $json | jq -r '.initial_windows[0].block_ids[0]')
export ORCH_SESSION=$sid REX_BLOCK=$blk   # this test's own orchestrator, not the one from lib.sh
orch-layout $blk >/dev/null; assert_eq 0 $? "layout 1"
orch-layout $blk >/dev/null; assert_eq 0 $? "layout 2 (idempotent)"
sleep 1
blocks=$(rex block ls -s $sid --json)
assert_eq 1 "$(print -r -- $blocks | jq '[.blocks[] | select(.label=="map-usm")] | length')" "one map-usm"
assert_eq 1 "$(print -r -- $blocks | jq '[.blocks[] | select(.label=="map-mech")] | length')" "one map-mech"
usm=$(print -r -- $blocks | jq -r '.blocks[] | select(.label=="map-usm") | .block_id')
assert_contains "$(rex capture -s $sid -b $usm 2>/dev/null)" "Chưa có việc nào đang chạy." "usm pane renders placeholder"
# two sessions, each with its own run: each map pane follows its own session's run
source $BIN/_orch-common
repo=$(mk_repo)
sj1=$json; sj2=$(rex new $T_PREFIX-layout2 --json --cwd /tmp)
sid2=$(print -r -- $sj2 | jq -r .session_id); blk2=$(print -r -- $sj2 | jq -r '.initial_windows[0].block_ids[0]')
r1=$(ORCH_SESSION=$sid REX_BLOCK=$blk $BIN/orch-run-new $repo "orchtest alpha")
r2=$(ORCH_SESSION=$sid2 REX_BLOCK=$blk2 $BIN/orch-run-new $repo "orchtest bravo")
[[ $r1 != $r2 && -f $ORCH_RUNS/CURRENT.${blk#block:} && -f $ORCH_RUNS/CURRENT.${blk2#block:} ]]; assert_eq 0 $? "two pointers"
orch-layout $blk >/dev/null; ORCH_SESSION=$sid2 orch-layout $blk2 >/dev/null
sleep 2
u1=$(rex block ls -s $sid --json | jq -r '.blocks[] | select(.label=="map-usm") | .block_id')
u2=$(rex block ls -s $sid2 --json | jq -r '.blocks[] | select(.label=="map-usm") | .block_id')
c1=$(rex capture -s $sid -b $u1 2>/dev/null); c2=$(rex capture -s $sid2 -b $u2 2>/dev/null)
assert_contains "$c1" "orchtest-alpha" "session 1 map shows its run"
assert_not_contains "$c1" "orchtest-bravo" "session 1 map does not show the other run"
assert_contains "$c2" "orchtest-bravo" "session 2 map shows its run"
assert_not_contains "$c2" "orchtest-alpha" "session 2 map does not show the other run"
finish
