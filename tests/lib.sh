# Shared test helpers. Source from tests/test_*.sh (zsh).
ROOT=${0:A:h:h}
BIN=$ROOT/bin
# bin/ is NOT on PATH: scripts must call siblings by $ORCH_BIN, like in real use. Tests call bin/x via these wrappers.
for _s in $BIN/orch-*(N); do eval "${_s:t}() { $_s \"\$@\" }"; done
export ORCH_CLAUDE=$ROOT/tests/fake-claude
export ORCH_TEST_NOGATE=1   # skip the APPROVED gate; gate tests unset it
export ORCH_TEST_NOAPPROVE=1   # worker-start only: test_merge unsets NOGATE for orch-merge yet still starts workers
export ORCH_MAX_BUDGET=1000   # default cap $10 would trip tests starting many workers; cap tests set their own
T_PASS=0
T_FAIL=0

assert_eq() { # expected actual name
  if [[ "$1" == "$2" ]]; then T_PASS=$((T_PASS+1)); else
    T_FAIL=$((T_FAIL+1)); print -r -- "  FAIL $3"; print -r -- "    want: ${(q+)1}"; print -r -- "    got:  ${(q+)2}"; fi
}
assert_contains() { # haystack needle name
  if [[ "$1" == *"$2"* ]]; then T_PASS=$((T_PASS+1)); else
    T_FAIL=$((T_FAIL+1)); print -r -- "  FAIL $3"; print -r -- "    missing: ${(q+)2}"; print -r -- "    in: ${(q+)1[1,400]}"; fi
}
assert_not_contains() {
  if [[ "$1" != *"$2"* ]]; then T_PASS=$((T_PASS+1)); else
    T_FAIL=$((T_FAIL+1)); print -r -- "  FAIL $3"; print -r -- "    unexpected: ${(q+)2}"; fi
}
mk_tmp() { mktemp -d "${TMPDIR:-/tmp}/orchtest.XXXXXX"; }
mk_repo() { # echoes path of a fresh git repo with one commit
  local d; d=$(mk_tmp)/repo; mkdir -p $d
  git -C $d init -q -b main && print hi > $d/README.md && git -C $d add . && git -C $d -c user.name=t -c user.email=t@t commit -qm init
  print -r -- $d
}
# Every session this test process makes is labelled $T_PREFIX-<name>, so test files running at the same time never
# count or kill each other's sessions. ORCH_TEST_RUN (set by run.sh) groups them per suite run for its leftover check.
T_PREFIX=orchtest-${ORCH_TEST_RUN:-solo}-$$
nsess_own() { rex ls --json | jq --arg p "$T_PREFIX-" '[.sessions[] | select(.label|startswith($p))] | length'; }
rex_kill_orchtest() {   # only this process's sessions
  local ids; ids=(${(f)"$(rex ls --json 2>/dev/null | jq -r --arg p "$T_PREFIX-" '.sessions[] | select(.label|startswith($p)) | .session_id')"})
  (( ${#ids} )) && rex session kill ${ids[@]} >/dev/null 2>&1
  return 0
}
# With ORCH_TEST_NO_REX=1 (run.sh --no-rex) no session is made: only tests that never talk to Rex may run that way.
if [[ -z $ORCH_TEST_NO_REX ]]; then
  # zsh: an EXIT trap set inside a function fires when the function returns, so set it here.
  trap rex_kill_orchtest EXIT
  rex_cleanup_trap() { :; }
  # Code under test derives the session from $REX_BLOCK. Never let it be the user's real pane: every test
  # gets its own throwaway orchestrator session ($T_PREFIX-lib); tests that need more override these.
  _lib_j=$(rex new $T_PREFIX-lib --json --cwd /tmp)
  export ORCH_SESSION=$(print -r -- $_lib_j | jq -r .session_id)
  export REX_BLOCK=$(print -r -- $_lib_j | jq -r '.initial_windows[0].block_ids[0]')
  [[ $ORCH_SESSION == session:* && $REX_BLOCK == block:* ]] || { print -u2 "tests/lib.sh: cannot create the $T_PREFIX-lib session"; exit 1; }
fi
# Rex state read right after a Rex command can lag: poll (<= 5 s) until the command's output equals <want>, then assert.
# assert_soon <want> <name> <cmd...>
assert_soon() {
  local want=$1 name=$2 i=0 got; shift 2
  while (( i < 50 )); do got=$("$@" 2>/dev/null); [[ $got == $want ]] && break; sleep 0.1; i=$((i+1)); done
  assert_eq "$want" "$got" "$name"
}
nblocks_in() { rex block ls -s $1 --json | jq --arg w $2 '[.blocks[] | select(.window_id==$w)] | length'; }   # session window
tab_label() { rex window ls -s $1 --json | jq -r --arg w $2 '.windows[]? | select(.window_id==$w) | .label'; }  # session window
tabs_in() { rex window ls -s $1 --json | jq '.windows | length'; }
# drag_window <from session> <window> <to session>: like the user dragging a tab. The source session never ends up
# empty (an empty session may vanish): a keepalive tab is added first. 0 only when the window is seen in <to>.
drag_window() {
  local i=0
  (( $(tabs_in $1) < 2 )) && { rex window new -s $1 --focus=false keepalive >/dev/null 2>&1 || return 1; }
  rex window move -s $1 $2 --to $3 >/dev/null 2>&1 || return 1
  while (( i < 50 )); do [[ -n $(tab_label $3 $2) ]] && return 0; sleep 0.1; i=$((i+1)); done
  return 1
}
wait_for() { # file pattern [timeout_s] -> 0 when grep finds pattern
  local f=$1 p=$2 t=${3:-15} i=0
  while (( i < t*10 )); do grep -q -- "$p" "$f" 2>/dev/null && return 0; sleep 0.1; i=$((i+1)); done
  return 1
}
finish() { print -r -- "  $T_PASS passed, $T_FAIL failed"; (( T_FAIL == 0 )); }
