#!/bin/zsh
# Run every tests/test_*.sh, then go tests in orchmap/. Exit non-zero if any fail.
cd ${0:A:h:h}
fail=0
# windows of every session that is NOT orchtest*: the suite must not touch them (a leaked tab is not a leaked session)
# Known limit: this compares ALL windows of every non-orchtest session, so a tab the user opens or closes by hand
# while the suite runs makes it FAIL spuriously. Accepted: a false alarm is better than a silent leak.
real_windows() {
  local ids id; ids=(${(f)"$(rex ls --json 2>/dev/null | jq -r '.sessions[] | select(.label|startswith("orchtest")|not) | .session_id')"})
  for id in $ids; do print -r -- "$id $(rex window ls -s $id --json 2>/dev/null | jq -r '[.windows[].window_id] | sort | join(",")')"; done | sort
}
before=$(real_windows)
for t in tests/test_*.sh(N); do
  [[ -n $1 && $t != *$1* ]] && continue
  print -r -- "== ${t:t}"
  if zsh $t; then print -r -- "PASS ${t:t}"; else print -r -- "FAIL ${t:t}"; fail=1; fi
done
if [[ -z $1 && -f orchmap/go.mod ]]; then
  print -r -- "== go test"
  if (cd orchmap && go test ./... 2>&1); then print "PASS go test"; else print "FAIL go test"; fail=1; fi
fi
left=$(rex ls --json 2>/dev/null | jq -r '.sessions[] | select(.label|startswith("orchtest")) | .label')
[[ -n $left ]] && { print -r -- "FAIL leftover sessions: $left"; fail=1; }
after=$(real_windows)
if [[ $before != $after ]]; then
  print -r -- "FAIL windows of non-orchtest sessions changed during the suite"
  diff <(print -r -- $before) <(print -r -- $after)
  fail=1
fi
exit $fail
