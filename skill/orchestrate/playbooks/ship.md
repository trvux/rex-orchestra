# Playbook: ship

Stage the run branch, put it through an independent checker, then open a PR. Use after every worker has been merged.

1. **Stage:** write `$RUN/stage.md` with one `STAGE: <cmd>` line per command (full test suite, build, smoke test; optional `LINK: <paths>` for gitignored files), then `bin/orch-stage $RUN`. It runs them in a clean worktree of the run branch HEAD (`$RUN/wt-stage`, kept for trying the result by hand), log in `$RUN/stage.log`. Exit 1 → assign a worker to fix, then stage again. If the project has nothing to run, skip this step and write no `stage.md`.
   Done when: it prints `PASS`, or there is nothing to stage.
2. **Write `$RUN/review.md`:** the user's original request verbatim, how to try it out, the acceptance criteria. Don't describe how you did it — the reviewer must start with a clean context.
   Done when: someone who knows nothing about the run can check it from this file.
3. **Start the reviewer:** `bin/orch-review $RUN`. It runs worker `R<n>` (sonnet, no code changes) in its own worktree at the HEAD of the run branch, and prints the block id.
   Done when: you have a block id.
4. **Wait** for the `R<n> finished` line from `orch-listen`. Don't poll. The reviewer does not go through `orch-verify` / `orch-merge`.
   Done when: you see that line. If it is `limit`, handle the exhausted quota as in §7 of `../SKILL.md`.
5. **Collect the result:** `bin/orch-review $RUN --collect`. It writes `$RUN/verdict` (the verdict and the sha that was checked).
   - exit 0 (PASS) → step 6.
   - exit 1 (FAIL) → read the reviewer's reasons, assign a worker to fix (new brief, verify and merge as usual; extra spending caps follow §5), then go back to step 1. At most 2 fix rounds; if it still FAILs, ask the user.
   - exit 2 (no result yet, no `VERDICT` line, or the reviewer edited files) → don't treat it as PASS; tell the user why.

   Done when: the verdict is PASS.
6. **Open the PR:** `bin/orch-ship $RUN`. It pushes the run branch to `orch/<slug>`, creates the PR, and prints the URL. If it prints `REFUSED` (exit 6: no review or staging PASS yet, or the branch changed after the check) → go back to step 1 if staging is missing or the branch changed, otherwise ask the user. Don't push or create the PR by hand to get around it.
   Done when: you have the PR URL.
7. **Hand over** as in §8 of `../SKILL.md`, with the URL. **Ask the user before merging the PR, tagging, or deploying.**
   Done when: the user has received the handoff.

## Rollback
Only when the user wants merged work undone; ask first.
- One worker, still on the run branch: `bin/orch-rollback $RUN <W>`. It reverts that merge and re-runs the other workers' `CHECK`. `ROLLEDBACK` drops the verdict and staging result → go back to step 1. `CONFLICT` / `BROKE` / `FAILED` leave the branch as it was → ask the user.
- The PR is already merged: `bin/orch-rollback $RUN --shipped`. It prepares a local `revert/<slug>` branch and prints the push and PR commands; it never pushes. Show them to the user.
