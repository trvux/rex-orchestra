#!/bin/zsh
# Run every tests/test_*.sh, then go tests in orchmap/. Exit non-zero if any fail.
cd ${0:A:h:h}
fail=0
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
exit $fail
