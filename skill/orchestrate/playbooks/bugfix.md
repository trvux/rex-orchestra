# Playbook: bugfix

Use when some behavior is currently wrong. § numbers refer to `../SKILL.md`. Map, brief, approval, running, verify, and merge follow §4–§7.

1. **Reproduce with a failing test.** Write down the symptom, the correct behavior, and the steps that trigger the bug. Give worker T the job of writing only the test, not fixing code. T's `CHECK` must still hold after the bug is fixed (e.g. the test file exists and parses), because `orch-merge` re-runs it on later merges. Merge T, then run the test yourself in `$RUN/wt-main`.
   Done when: the test fails because of that symptom, not because of a setup error. Can't reproduce → ask the user; don't fix blind.
2. **Find the root cause.** Read the code, tracing from the failing test back to the cause. If it takes a lot of experimenting, hand it to a read-only worker.
   Done when: you can say in one sentence "it fails because …, at `file:line`", and that explains every symptom.
3. **Assign a worker to fix it.** The brief states the cause from step 2; T's test file is in `PROTECTED`; `CHECK` runs that test along with related tests.
   Done when: the worker reports `finished`.
4. **Verify and merge.**
   Done when: `MERGED`, and the reproducing test is green on the run branch.
5. **Independent review:** do `ship.md` steps 1–4.
   Done when: the verdict is PASS.
6. **Ship:** do `ship.md` from step 5.
   Done when: the PR URL has been handed over.
