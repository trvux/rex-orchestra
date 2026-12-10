#!/bin/zsh
# Run every tests/test_*.sh, then go tests in orchmap/. Exit non-zero if any fail.
# usage: run.sh [--no-rex] [name filter]
# --no-rex (CI): only what runs without Rex, plus go test; everything left out is printed as SKIP.
cd ${0:A:h:h}
fail=0
norex=
[[ $1 == --no-rex ]] && { norex=1; shift; }
# Test files that run without Rex (some only in part: they print their own SKIP line). A new test is skipped until listed.
NOREX_TESTS=(doctor fake_claude install ops rollback runsh_guard sandbox score skill_text stage usage)
unset ORCH_TEST_NO_REX
export ORCH_TEST_RUN=r$$   # test sessions are labelled orchtest-$ORCH_TEST_RUN-...: other suite runs are not our leftovers
# Leak guard: snapshot "session<TAB>window_id<TAB>label" of every session that is NOT orchtest*, before and after.
# FAIL only if a window labelled orchtest* appeared there (a test leaked a tab into a real session). Tabs the user
# opens/closes by hand, or sessions that come and go, are ignored (see tests/leakcheck.sh).
real_windows() {
  local ids id; ids=(${(f)"$(rex ls --json 2>/dev/null | jq -r '.sessions[] | select(.label|startswith("orchtest")|not) | .session_id')"})
  for id in $ids; do rex window ls -s $id --json 2>/dev/null | jq -r --arg s $id '.windows[]? | [$s, .window_id, .label] | @tsv'; done
}
tmpd=$(mktemp -d "${TMPDIR:-/tmp}/orchtest.XXXXXX"); trap "rm -rf $tmpd" EXIT
if [[ -n $norex ]]; then
  export ORCH_TEST_NO_REX=1
  unset REX_BLOCK ORCH_SESSION
  # A listed test that still calls rex must fail here as it would in CI, never reach the user's real Rex.
  print -r -- '#!/bin/sh
echo "run.sh --no-rex: a test called rex $*" >&2
exit 127' > $tmpd/rex
  chmod +x $tmpd/rex
  path=($tmpd $path)
else
  real_windows > $tmpd/before
fi
skipped=()
for t in tests/test_*.sh(N); do
  [[ -n $1 && $t != *$1* ]] && continue
  if [[ -n $norex ]] && (( ! ${NOREX_TESTS[(Ie)${${t:t:r}#test_}]} )); then
    print -r -- "SKIP ${t:t} (needs Rex)"; skipped+=(${t:t}); continue
  fi
  print -r -- "== ${t:t}"
  if zsh $t; then print -r -- "PASS ${t:t}"; else print -r -- "FAIL ${t:t}"; fail=1; fi
done
if [[ -z $1 && -f orchmap/go.mod ]]; then
  print -r -- "== go test"
  if (cd orchmap && go test ./... 2>&1); then print "PASS go test"; else print "FAIL go test"; fail=1; fi
fi
if [[ -n $norex ]]; then
  print -r -- "skipped ${#skipped} test files that need Rex: $skipped"
  exit $fail
fi
left=$(zsh tests/leftover.sh $ORCH_TEST_RUN) || { print -r -- "FAIL leftover sessions: $left"; fail=1; }
real_windows > $tmpd/after
if ! leaks=$(zsh tests/leakcheck.sh $tmpd/before $tmpd/after); then
  print -r -- "FAIL orchtest windows leaked into non-orchtest sessions"
  print -r -- $leaks
  fail=1
fi
exit $fail
