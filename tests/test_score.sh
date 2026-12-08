#!/bin/zsh
source ${0:A:h}/lib.sh
T=$'\t'
row() { print -r -- "$1$T$2$T$3$T$4$T$5"; }
assert_eq "$(row haiku low auto 15 0.5)"    "$(orch-score 0 0 0 0)" "0000"
assert_eq "$(row haiku low auto 15 0.5)"    "$(orch-score 1 1 0 0)" "sum2"
assert_eq "$(row sonnet low auto 30 2)"     "$(orch-score 1 1 1 0)" "sum3"
assert_eq "$(row sonnet low auto 30 2)"     "$(orch-score 2 2 0 0)" "sum4"
assert_eq "$(row sonnet medium auto 50 4)"  "$(orch-score 2 2 1 0)" "sum5"
assert_eq "$(row sonnet medium auto 50 4)"  "$(orch-score 2 2 1 1)" "sum6"
assert_eq "$(row sonnet high auto 80 6)"    "$(orch-score 2 2 2 1)" "sum7"
assert_eq "$(row sonnet high manual 80 6)"  "$(orch-score 2 2 2 2)" "sum8 consequence2"
assert_eq "$(row haiku low manual 15 0.5)"  "$(orch-score 0 0 0 2)" "low sum consequence2"
orch-score 3 0 0 0 >/dev/null 2>&1; assert_eq 2 $? "out of range"
orch-score 1 1 >/dev/null 2>&1;     assert_eq 2 $? "wrong count"
orch-score a 0 0 0 >/dev/null 2>&1; assert_eq 2 $? "not a number"
finish
