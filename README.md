# rex-orchestra

One person, one Orchestrator, many workers. You give a Claude Code session a task; it plans, splits the work among `claude -p` workers running in Rex panes (each in its own git worktree), checks their results, and opens a PR that passed an independent review.

Only Rex + Claude Code are supported.

## Requirements

- macOS and zsh
- Rex
- [Claude Code](https://claude.com/claude-code) (`claude`)
- `jq`, `git`
- `gh`, logged in, for opening PRs
- Go 1.24+, to build the map viewer (`orchmap/`)

## Install

```sh
git clone https://github.com/trvux/rex-orchestra.git
cd rex-orchestra
bin/orch-install
```

`orch-install` checks that `rex`, `jq`, `git` and `claude` are on your `PATH`, then symlinks `skill/orchestrate` to `~/.claude/skills/orchestrate`. It is safe to re-run. Keep the clone where it is: the skill runs the scripts from it.

## Use

Start Claude Code inside a Rex pane, in a git project with no uncommitted changes, and type:

```
/orchestrate <what you want done>
```

1. **Plan.** The Orchestrator writes a task map (shown in panes beside it) and a brief per worker, then waits for your approval. No worker starts before that.
2. **Workers.** Each runs in its own pane and worktree, sandboxed, with a spending cap. The total across a run is limited to $10 unless you raise it (`ORCH_MAX_BUDGET`). Dollar figures are API prices; on a subscription plan, usage counts against your quota.
3. **Verify.** `orch-verify` checks each result itself (exit status, permission denials, commit, file scope, and the brief's check command). Passing branches are merged one at a time into the run branch.
4. **Independent review.** A fresh reviewer that did not write the code tries the merged result and returns `PASS` or `FAIL` for that exact commit.
5. **PR.** `orch-ship` pushes the branch to `origin` and opens a PR only if the review passed for the current commit. It never merges, tags, deploys or force pushes.

Run data goes to `runs/` inside the clone (override with `ORCH_RUNS`).

## Limitations

- Parallel sessions plus an independent review cost tokens and quota. Small tasks are not worth splitting.
- Merging one branch at a time can still hit conflicts, or leave a design that doesn't fit together, when the parts are tightly coupled.
- It needs this exact stack: macOS, zsh, Rex, Claude Code, `jq`, `git`, `gh`, and Go. Verification is a script, so it is repeatable; the independent review is an LLM, so it is not deterministic. Quality depends on the briefs and acceptance criteria.

## Tests

```sh
zsh tests/run.sh
```

The full suite needs a running Rex. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE)

## Acknowledgements

The workflow (principles, playbooks, independent verification) is adapted and rewritten from [pstack](https://github.com/cursor/plugins/tree/main/pstack) by Lauren Tan (MIT).
