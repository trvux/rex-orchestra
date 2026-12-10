# Playbook: ship

Put the run branch through an independent checker, then open a PR. Use after every worker has been merged.

1. **Write `$RUN/review.md`:** the user's original request verbatim, how to try it out, the acceptance criteria. Don't describe how you did it — the reviewer must start with a clean context.
   Done when: someone who knows nothing about the run can check it from this file.
2. **Start the reviewer:** `bin/orch-review $RUN`. It runs worker `R<n>` (sonnet, no code changes) in its own worktree at the HEAD of the run branch, and prints the block id.
   Done when: you have a block id.
3. **Wait** for the `R<n> finished` line from `orch-listen`. Don't poll. The reviewer does not go through `orch-verify` / `orch-merge`.
   Done when: you see that line. If it is `limit`, handle the exhausted quota as in §7 of `../SKILL.md`.
4. **Collect the result:** `bin/orch-review $RUN --collect`. It writes `$RUN/verdict` (the verdict and the sha that was checked).
   - exit 0 (PASS) → step 5.
   - exit 1 (FAIL) → read the reviewer's reasons, assign a worker to fix (new brief, verify and merge as usual; extra spending caps follow §5), then go back to step 2. At most 2 fix rounds; if it still FAILs, ask the user.
   - exit 2 (no result yet, no `VERDICT` line, or the reviewer edited files) → don't treat it as PASS; tell the user why.

   Done when: the verdict is PASS.
5. **Open the PR:** `bin/orch-ship $RUN`. It pushes the run branch to `orch/<slug>`, creates the PR, and prints the URL. If it prints `REFUSED` (exit 6: no PASS yet, or the branch changed after the check) → go back to step 2 if the branch changed, otherwise ask the user. Don't push or create the PR by hand to get around it.
   Done when: you have the PR URL.
6. **Hand over** as in §8 of `../SKILL.md`, with the URL. **Ask the user before merging the PR, tagging, or deploying.**
   Done when: the user has received the handoff.
