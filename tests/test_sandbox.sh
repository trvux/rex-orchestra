#!/bin/zsh
source ${0:A:h}/lib.sh
source $BIN/_orch-common
unset ORCH_NO_SANDBOX ORCH_ALLOW_DOMAINS
tmp=$(mk_tmp)
export FAKE_ARGS_LOG=$tmp/args
proj=$(cd $(mk_repo) && pwd -P)
run=$tmp/run; mkdir -p $run
print "PROJECT=$proj" > $run/run.env
: > $run/events.tsv
# workers.tsv: W block role model effort perm turns budget cwd wt
print -r -- "A"$'\t-\tworker\tsonnet\tlow\tauto\t5\t1\t'"$proj"$'\t-' > $run/workers.tsv

run_exec() { : > $FAKE_ARGS_LOG; orch-worker-exec $run A "$@" -- do it >/dev/null 2>&1; grep -- "-p" $FAKE_ARGS_LOG | head -1; }

args=$(run_exec --allow Read --allow Bash)
assert_contains "$args" $'\t--settings\t' "--settings present"
f=$run/A.settings.json
[[ -s $f ]]; assert_eq 0 $? "settings file written"
assert_eq "false" "$(jq '.sandbox | has("filesystem")' $f)" "no filesystem.allowWrite"
assert_eq "true" "$(jq -r '.sandbox.enabled and .sandbox.autoAllowBashIfSandboxed' $f)" "sandbox enabled + autoAllow"
assert_eq "true" "$(jq '.sandbox.failIfUnavailable == true and .sandbox.allowUnsandboxedCommands == false' $f)" "fail closed, no unsandboxed commands"
assert_eq '{"strictAllowlist":true,"allowedDomains":[]}' "$(jq -c '.sandbox.network' $f)" "network: strict, no domains by default"
assert_eq "~/.npmrc ~/.config/gh ~/.kube ~/.docker ~/.git-credentials" "$(jq -r '[.sandbox.credentials.files[] | select(.mode=="deny") | .path] | join(" ")' $f)" "credential files denied"
assert_eq "GITHUB_TOKEN GH_TOKEN NPM_TOKEN" "$(jq -r '[.sandbox.credentials.envVars[] | select(.mode=="deny") | .name] | join(" ")' $f)" "credential env vars denied"
assert_eq "true" "$(jq '.permissions.blockWritesOutsideWorkingDirectories' $f)" "block writes outside working dirs"
assert_eq "Read(~/.ssh/**) Read(~/.aws/**) Read(~/.config/gh/**)" "$(jq -r '.permissions.deny | join(" ")' $f)" "secret reads denied"
assert_eq "${run:A}/A.settings.json" "$(print -r -- $args | tr '\t' '\n' | grep -A1 -x -- --settings | tail -1)" "--settings points at the file"
before=${args%%--settings*}; after=${args#*--settings}
assert_not_contains "$before" "--allowedTools" "--settings before --allowedTools"
assert_contains "$after" "--allowedTools" "--allowedTools after --settings"
assert_contains "$(cat $run/log.md)" "sandbox bật" "log says sandbox on"

ORCH_ALLOW_DOMAINS="  github.com   *.npmjs.org " run_exec >/dev/null
assert_eq '["github.com","*.npmjs.org"]' "$(jq -c '.sandbox.network.allowedDomains' $f)" "ORCH_ALLOW_DOMAINS split on spaces"

rm -f $run/A.settings.json $run/log.md
args=$(ORCH_NO_SANDBOX=1 run_exec --allow Read)
assert_not_contains "$args" "--settings" "ORCH_NO_SANDBOX: no --settings"
[[ ! -e $run/A.settings.json ]]; assert_eq 0 $? "ORCH_NO_SANDBOX: no settings file"
assert_contains "$(cat $run/log.md)" "sandbox tắt" "log says sandbox off"

[[ -n $ORCH_TEST_NO_REX ]] && { print "  SKIP needs Rex: sandbox settings through orch-worker-start/resume"; finish; exit; }

# --- through the real orch-worker-start / orch-worker-resume: the variable must reach the pane
export ORCH_RUNS=$tmp/runs
run=$(orch-run-new $(mk_repo) "orchtest sandbox")
print "OWNS: -" > $run/brief-A.md
last_args() { grep -- "-p" $FAKE_ARGS_LOG | tail -1; }
# turn <n> <cmd...>: run the command, wait for worker turn n to finish
turn() { local n=$1; shift; : > $FAKE_ARGS_LOG; "$@" >/dev/null; assert_eq 0 $? "turn $n: $1:t"; wait_for $run/events.tsv $'A\tfinished\t'$n 15; assert_eq 0 $? "turn $n finished"; }

ORCH_NO_SANDBOX=1 turn 1 $BIN/orch-worker-start $run A x 0 0 0 0
assert_contains "$(last_args)" "-p" "start: fake claude ran"
assert_not_contains "$(last_args)" "--settings" "start with ORCH_NO_SANDBOX: no --settings"
# the pane shell still has ORCH_NO_SANDBOX=1 from the start: a resume without it turns the sandbox back on
turn 2 $BIN/orch-worker-resume $run A --allow Read -- again
assert_contains "$(last_args)" "--settings" "resume without ORCH_NO_SANDBOX: sandbox on"
assert_eq '[]' "$(jq -c '.sandbox.network.allowedDomains' $run/A.settings.json)" "no domains in pane by default"
ORCH_NO_SANDBOX=1 turn 3 $BIN/orch-worker-resume $run A --allow Read -- again
assert_contains "$(last_args)" "--resume" "resume: fake claude resumed"
assert_not_contains "$(last_args)" "--settings" "resume with ORCH_NO_SANDBOX: no --settings"

# ORCH_ALLOW_DOMAINS must reach the pane through orch-worker-start
print "OWNS: -" > $run/brief-B.md
ORCH_ALLOW_DOMAINS="github.com pypi.org" $BIN/orch-worker-start $run B x 0 0 0 0 >/dev/null
assert_eq 0 $? "start B"
wait_for $run/events.tsv $'B\tfinished\t1' 15; assert_eq 0 $? "B finished"
assert_eq '["github.com","pypi.org"]' "$(jq -c '.sandbox.network.allowedDomains' $run/B.settings.json)" "start: domains reach the pane"

finish
