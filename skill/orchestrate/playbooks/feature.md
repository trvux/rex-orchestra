# Playbook: feature

Use for new features and anything that fits no other playbook. § numbers refer to `../SKILL.md`.

1. **Clarify the requirements.** Ask about anything vague; write down the acceptance criteria and how to try it out, and record them in `$RUN/log.md` after creating the run (§4), along with the user's request verbatim.
   Done when: each criterion can be checked with one command or one concrete action.
2. **Draw the map.** Decide whether to split (§3), write `map.md`, briefs, scores (§4).
   Done when: every acceptance criterion is in the "done when" of at least one card, and in a brief's `CHECK` if a machine can check it.
3. **Ask for approval** (§5).
   Done when: the user has agreed and `orch-approve` has been run.
4. **Run workers** (§6).
   Done when: every worker has reported `finished`.
5. **Verify and merge** each worker (§7).
   Done when: every card is `x` and every worker branch is `MERGED` into the run branch.
6. **Independent review:** do `ship.md` steps 1–4.
   Done when: the verdict is PASS.
7. **Ship:** do `ship.md` from step 5.
   Done when: the PR URL has been handed over.
