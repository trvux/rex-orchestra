#!/bin/zsh
source ${0:A:h}/lib.sh
d=$(mk_tmp)
out=$($ORCH_CLAUDE -p hi --output-format stream-json)
assert_eq result "$(print -r -- $out | tail -1 | jq -r .type)" "last line is result"
assert_eq success "$(print -r -- $out | tail -1 | jq -r .subtype)" "default success"

print 'FAKE_SUBTYPE=error_max_turns; FAKE_EXIT=1' > $d/plan
out=$(FAKE_PLAN=$d/plan $ORCH_CLAUDE -p hi); code=$?
assert_eq 1 $code "plan exit code"
assert_eq error_max_turns "$(print -r -- $out | tail -1 | jq -r .subtype)" "plan subtype"

out=$(FAKE_ARGS_LOG=$d/args $ORCH_CLAUDE -p hi --resume abc --max-turns 5)
assert_eq abc "$(print -r -- $out | tail -1 | jq -r .session_id)" "resume keeps sid"
assert_contains "$(cat $d/args)" $'--max-turns\t5' "args logged"
out=$(FAKE_LIMIT=1 $ORCH_CLAUDE -p hi 2>/dev/null); code=$?
assert_eq 1 $code "limit exit code"
assert_eq error_during_execution "$(print -r -- $out | tail -1 | jq -r .subtype)" "limit subtype"
assert_eq true "$(print -r -- $out | tail -1 | jq -r .is_error)" "limit is_error"
assert_contains "$(print -r -- $out | tail -1 | jq -r .result)" "hit your limit" "limit message"
out=$(FAKE_LIMIT=nores $ORCH_CLAUDE -p hi 2>$d/err); code=$?
assert_eq 1 $code "nores exit code"
assert_eq 0 $(print -r -- $out | grep -c '"type":"result"') "nores has no result line"
assert_contains "$(cat $d/err)" "hit your limit" "nores stderr"
assert_eq t@example.com "$($ORCH_CLAUDE auth status | jq -r .email)" "auth status default email"
assert_eq a@b.c "$(FAKE_EMAIL=a@b.c $ORCH_CLAUDE auth status | jq -r .email)" "auth status email from env"
print -l FAKE_EMAIL=p@q.r "touch $d/ran" > $d/plan
assert_eq p@q.r "$(FAKE_PLAN=$d/plan $ORCH_CLAUDE auth status | jq -r .email)" "auth status email from plan"
[[ -e $d/ran ]]; assert_eq 1 $? "auth status does not run the plan"
FAKE_ARGS_LOG=$d/authargs $ORCH_CLAUDE auth status >/dev/null
[[ -e $d/authargs ]]; assert_eq 1 $? "auth status not in args log"
finish
