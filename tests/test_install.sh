#!/bin/zsh
# orch-install from a copy of the repo in an arbitrary directory, with a fake HOME. Needs no Rex.
ROOT=${0:A:h:h}
T_PASS=0 T_FAIL=0
assert_eq() { # expected actual name
  if [[ "$1" == "$2" ]]; then T_PASS=$((T_PASS+1)); else
    T_FAIL=$((T_FAIL+1)); print -r -- "  FAIL $3"; print -r -- "    want: ${(q+)1}"; print -r -- "    got:  ${(q+)2}"; fi
}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/orchtest.XXXXXX"); tmp=${tmp:A}
trap "rm -rf ${(q)tmp}" EXIT
repo="$tmp/some where/clone"; home=$tmp/home; stubs=$tmp/stubs
mkdir -p $repo $home $stubs
cp -R $ROOT/bin $ROOT/skill $repo/
for c in ln mkdir; do ln -s ${commands[$c]} $stubs/$c; done
for c in rex jq git claude; do print '#!/bin/sh' > $stubs/$c; chmod +x $stubs/$c; done
install() { env HOME=$home PATH=$stubs $repo/bin/orch-install 2>&1; }
link=$home/.claude/skills/orchestrate

out=$(install); assert_eq 0 $? "install on a fresh HOME: $out"
assert_eq "$repo/skill/orchestrate" "${link:A}" "symlink points into the clone"
out=$(install); assert_eq 0 $? "second run: $out"
assert_eq "$repo/skill/orchestrate" "${link:A}" "symlink unchanged after second run"
[[ ! -e $repo/skill/orchestrate/orchestrate ]]; assert_eq 0 $? "no nested link"

# the lookup command written in SKILL.md, run exactly as written, finds the clone through the symlink
lookup=$(grep '^(cd .*skills/orchestrate' $link/SKILL.md)
assert_eq "$repo" "$(env HOME=$home /bin/sh -c $lookup)" "SKILL.md lookup (sh) finds the repo"
[[ -f $link/playbooks/ship.md && -f $link/PRINCIPLES.md ]]; assert_eq 0 $? "playbooks reachable through the link"

runs_root() { env -u ORCH_RUNS "$@" HOME=$home /bin/zsh -c 'source $1; orch_runs_root' - $repo/bin/_orch-common; }
assert_eq "$repo/runs" "$(runs_root)" "default runs root follows the clone"
assert_eq "$tmp/elsewhere" "$(runs_root ORCH_RUNS=$tmp/elsewhere)" "ORCH_RUNS overrides"

rm $link $stubs/rex $stubs/claude
out=$(install); assert_eq 1 $? "missing dependency fails"
assert_eq "orch-install: missing dependencies (not on PATH): rex claude" "$out" "missing ones are named"
[[ ! -e $link ]]; assert_eq 0 $? "nothing linked when dependencies are missing"
for c in rex claude; do print '#!/bin/sh' > $stubs/$c; chmod +x $stubs/$c; done

mkdir -p $link; out=$(install); assert_eq 1 $? "real directory is not replaced"
[[ -d $link && ! -L $link ]]; assert_eq 0 $? "directory left alone"

print -r -- "  $T_PASS passed, $T_FAIL failed"; (( T_FAIL == 0 ))
