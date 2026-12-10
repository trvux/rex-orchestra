# Contributing

1. **Issue.** Open an issue first: what happens, and when it counts as done.
2. **Branch.** One short-lived branch per issue: `fix/N-short-name` or `feat/N-short-name`, where `N` is the issue number.
3. **PR.** Keep it small and put `Closes #N` in the description.
4. **CI.** It must pass.
5. **Review.** A review is required before merge. `main` must always work.

## Tests

```sh
zsh tests/run.sh            # everything; needs a running Rex
zsh tests/run.sh --no-rex   # only the tests that do not need Rex
zsh tests/run.sh verify     # only test files whose path contains "verify"
```

While iterating, run the tests for what you changed; run the full suite once before opening the PR. Test behavior, and keep scripts safe to re-run. The design is in [docs/design.md](docs/design.md) and the working principles in [skill/orchestrate/PRINCIPLES.md](skill/orchestrate/PRINCIPLES.md).
