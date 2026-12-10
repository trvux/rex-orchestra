#!/bin/zsh
# Run every tests/test_*.sh, then go tests in orchmap/. Exit non-zero if any fail.
cd ${0:A:h:h}
fail=0
export ORCH_TEST_RUN=r$$   # test sessions are labelled orchtest-$ORCH_TEST_RUN-...: other suite runs are not our leftovers
# Leak guard: snapshot "session<TAB>window_id<TAB>label" of every session that is NOT orchtest*, before and after.
# FAIL only if a window labelled orchtest* appeared there (a test leaked a tab into a real session). Tabs the user
# opens/closes by hand, or sessions that come and go, are ignored (see tests/leakcheck.sh).
real_windows() {
  local ids id; ids=(${(f)"$(rex ls --json 2>/dev/null | jq -r '.sessions[] | select(.label|startswith("orchtest")|not) | .session_id')"})
  for id in $ids; do rex window ls -s $id --json 2>/dev/null | jq -r --arg s $id '.windows[]? | [$s, .window_id, .label] | @tsv'; done
}
tmpd=$(mktemp -d "${TMPDIR:-/tmp}/orchtest.XXXXXX"); trap "rm -rf $tmpd" EXIT
real_windows > $tmpd/before
for t in tests/test_*.sh(N); do
  [[ -n $1 && $t != *$1* ]] && continue
  print -r -- "== ${t:t}"
  if zsh $t; then print -r -- "PASS ${t:t}"; else print -r -- "FAIL ${t:t}"; fail=1; fi
done
if [[ -z $1 && -f orchmap/go.mod ]]; then
  print -r -- "== go test"
  if (cd orchmap && go test ./... 2>&1); then print "PASS go test"; else print "FAIL go test"; fail=1; fi
fi
left=$(zsh tests/leftover.sh $ORCH_TEST_RUN) || { print -r -- "FAIL leftover sessions: $left"; fail=1; }
real_windows > $tmpd/after
if ! leaks=$(zsh tests/leakcheck.sh $tmpd/before $tmpd/after); then
  print -r -- "FAIL orchtest windows leaked into non-orchtest sessions"
  print -r -- $leaks
  fail=1
fi
exit $fail
