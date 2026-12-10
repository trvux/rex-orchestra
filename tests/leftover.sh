#!/bin/zsh
# leftover.sh <run id>: print the labels of Rex sessions still alive from that suite run (label orchtest-<run id>-*)
# and exit 1 if there are any. Sessions of other runs are ignored.
[[ -n $1 ]] || { print -u2 "usage: leftover.sh <run id>"; exit 2; }
left=$(rex ls --json 2>/dev/null | jq -r --arg p "orchtest-$1-" '.sessions[] | select(.label|startswith($p)) | .label')
[[ -z $left ]] && exit 0
print -r -- $left
exit 1
