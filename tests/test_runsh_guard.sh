#!/bin/zsh
# g1: the run.sh leak guard fails only on orchtest* windows that appeared in a non-orchtest session.
source ${0:A:h}/lib.sh
tmp=$(mk_tmp); LC=$ROOT/tests/leakcheck.sh
T=$'\t'
print -- "session:1${T}win:1${T}main\nsession:1${T}win:2${T}vim\nsession:2${T}win:3${T}lab" > $tmp/b

# (1) user opens a tab, closes one, a session vanishes and a new one appears: no FAIL
print -- "session:1${T}win:1${T}main\nsession:1${T}win:9${T}new tab\nsession:4${T}win:7${T}other" > $tmp/a1
out=$(zsh $LC $tmp/b $tmp/a1); assert_eq 0 $? "benign changes: exit 0"; assert_eq "" "$out" "benign changes: no output"

# (2) orchtest-x window appears in a non-orchtest session: FAIL and reported
print -- "session:1${T}win:1${T}main\nsession:1${T}win:5${T}orchtest-x" > $tmp/a2
out=$(zsh $LC $tmp/b $tmp/a2); assert_eq 1 $? "leak: exit 1"
assert_contains "$out" "session=session:1 window_id=win:5 label=orchtest-x" "leak: reported"

# (3) an orchtest window already present before is not a leak
print -- "session:1${T}win:5${T}orchtest-x" > $tmp/b3
zsh $LC $tmp/b3 $tmp/a2 >/dev/null; assert_eq 0 $? "pre-existing orchtest window: exit 0"
finish
