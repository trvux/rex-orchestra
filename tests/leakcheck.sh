#!/bin/zsh
# leakcheck.sh <before> <after>: snapshot files of lines "session<TAB>window_id<TAB>label" (non-orchtest sessions).
# Prints a line per leaked window and exits 1 if a window labelled orchtest* is in <after> but its window_id was not in <before>.
# Other changes (user opens/closes tabs, sessions appear/vanish) are ignored.
before=$(<$1) after=$(<$2)
leaks=0
for line in ${(f)after}; do
  s=${line%%$'\t'*}; rest=${line#*$'\t'}; w=${rest%%$'\t'*}; l=${rest#*$'\t'}
  [[ $l == orchtest* ]] || continue
  [[ -n ${(M)${(f)before}:#*$'\t'$w$'\t'*} ]] && continue
  print -r -- "LEAK session=$s window_id=$w label=$l"; leaks=1
done
exit $leaks
