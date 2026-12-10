#!/bin/zsh
# Claude Code replaces $0..$9 and $ARGUMENTS in skill files with the user's arguments, so no file under skill/
# may contain them. Needs no Rex.
ROOT=${0:A:h:h}
hits=$(grep -rnE '\$([0-9]|ARGUMENTS)' $ROOT/skill)
case $? in
  1) exit 0 ;;
  0) print -r -- "  FAIL skill/ has text that Claude Code would substitute (write amounts as 'USD 2'):"
     print -r -- $hits; exit 1 ;;
  *) print -r -- "  FAIL grep error"; exit 1 ;;
esac
