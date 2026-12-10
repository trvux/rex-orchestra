#!/bin/zsh
# orch-doctor against a copy of the clone, with fake tools on a PATH of its own (no Rex, no network).
source ${0:A:h}/lib.sh
tmp=$(mk_tmp); tmp=${tmp:A}
unset ORCH_CLAUDE ORCH_GH
# setup [tool to leave out]: a fresh clone, HOME and tool directory in which every check passes
n=0
setup() {
  local c
  n=$((n+1)); d=$tmp/$n clone=$tmp/$n/clone tools=$tmp/$n/tools home=$tmp/$n/home
  mkdir -p $clone/bin $clone/orchmap $clone/skill/orchestrate $tools $home/.claude/skills
  cp $BIN/orch-doctor $clone/bin/
  print 'module orchmap\n\ngo 1.24.0' > $clone/orchmap/go.mod
  print 'package main' > $clone/orchmap/main.go
  link=$home/.claude/skills/orchestrate
  [[ $1 == link ]] || ln -s $clone/skill/orchestrate $link
  for c in rex jq git claude perl gh; do [[ $c == $1 ]] || tool $c; done
  [[ $1 == timeout ]] || tool timeout 'shift; exec "$@"'
  [[ $1 == go ]] || tool go 'echo "go version go1.25.1 darwin/arm64"'
  for c in sed head find; do ln -s =$c $tools/$c; done
}
tool() { print -r -- "#!/bin/sh"$'\n'"${2:-exit 0}" > $tools/$1; chmod +x $tools/$1; }
doctor() { HOME=$home PATH=$tools REX_BLOCK=${block-block:x} =zsh -f $clone/bin/orch-doctor; }
st() { print -r -- "$out" | awk -F'\t' -v n=$1 '$1==n{print $2}'; }

setup
out=$(doctor); assert_eq 0 $? "all good: exit 0"
assert_eq "rex jq git claude timeout perl gh go skill in-rex" "$(print -r -- "$out" | cut -f1 | paste -sd' ' -)" "one line per check"
assert_eq "ok ok ok ok ok ok ok ok ok ok" "$(print -r -- "$out" | cut -f2 | paste -sd' ' -)" "all ok"

for c in rex jq git claude timeout perl; do
  setup $c
  out=$(doctor); assert_eq 1 $? "no $c: exit 1"
  assert_eq FAIL "$(st $c)" "no $c: FAIL"
done

setup gh
out=$(doctor); assert_eq 0 $? "no gh: exit 0"; assert_eq warn "$(st gh)" "no gh: warn"
setup; tool gh 'exit 1'
out=$(doctor); assert_eq 0 $? "gh logged out: exit 0"; assert_eq warn "$(st gh)" "gh logged out: warn"

setup; block=""
out=$(doctor); assert_eq 0 $? "outside Rex: exit 0"; assert_eq warn "$(st in-rex)" "outside Rex: warn"
unset block

setup; tool go 'echo "go version go1.23.9 darwin/arm64"'
out=$(doctor); assert_eq 1 $? "old go: exit 1"; assert_eq FAIL "$(st go)" "old go: FAIL"
touch -t 202001010000 $clone/orchmap/main.go; print x > $clone/orchmap/orchmap; chmod +x $clone/orchmap/orchmap
out=$(doctor); assert_eq 0 $? "old go, fresh binary: exit 0"; assert_eq ok "$(st go)" "old go, fresh binary: ok"

setup go; print x > $clone/orchmap/orchmap; chmod +x $clone/orchmap/orchmap; touch -t 202001010000 $clone/orchmap/main.go
out=$(doctor); assert_eq ok "$(st go)" "no go, fresh binary: ok"
touch -t 201901010000 $clone/orchmap/orchmap
out=$(doctor); assert_eq FAIL "$(st go)" "no go, stale binary: FAIL"

setup link
out=$(doctor); assert_eq 1 $? "no skill link: exit 1"; assert_eq FAIL "$(st skill)" "no skill link: FAIL"
mkdir $d/other; ln -s $d/other $link
out=$(doctor); assert_eq FAIL "$(st skill)" "link to another clone: FAIL"

finish
