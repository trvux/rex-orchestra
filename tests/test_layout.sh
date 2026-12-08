#!/bin/zsh
source ${0:A:h}/lib.sh
export ORCH_RUNS=$(mk_tmp)/runs
json=$(rex new orchtest-layout --json --cwd /tmp)
sid=$(print -r -- $json | jq -r .session_id)
blk=$(print -r -- $json | jq -r '.initial_windows[0].block_ids[0]')
orch-layout $blk >/dev/null; assert_eq 0 $? "layout 1"
orch-layout $blk >/dev/null; assert_eq 0 $? "layout 2 (idempotent)"
sleep 1
blocks=$(rex block ls -s $sid --json)
assert_eq 1 "$(print -r -- $blocks | jq '[.blocks[] | select(.label=="map-usm")] | length')" "one map-usm"
assert_eq 1 "$(print -r -- $blocks | jq '[.blocks[] | select(.label=="map-mech")] | length')" "one map-mech"
usm=$(print -r -- $blocks | jq -r '.blocks[] | select(.label=="map-usm") | .block_id')
assert_contains "$(rex capture -s $sid -b $usm 2>/dev/null)" "Chưa có việc nào đang chạy." "usm pane renders placeholder"
finish
