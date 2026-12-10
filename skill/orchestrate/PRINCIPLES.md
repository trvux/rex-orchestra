# Principles

These apply to the Orchestrator and every worker. The Orchestrator puts the relevant ones into the brief, because workers don't see this file.

1. **Prove it works.** Something is done only when a command has really been run and you have its result: `CHECK` exits 0, `orch-verify` passes, a trial run exactly the way the user will use it. A worker saying "done" doesn't count.
2. **Fix root causes.** When something fails, find out why, be able to say it in one sentence, and fix it there. Don't add retries, catch and swallow exceptions, or special-case inputs to turn a test green.
3. **Sequence verifiable units.** Every card has a "done when" a machine can check. Verify and merge one before starting what depends on it.
4. **Test behavior, not implementation.** Tests call the public interface and compare observable results. Changing the internals while keeping the behavior must leave tests green.
5. **Boundary discipline.** Validate data where it enters (user input, files, network, other processes); trust it inside. A worker edits only within `OWNS`; an interface between two workers is written into both briefs before they start.
6. **Idempotent: re-running breaks nothing.** Any script or step can be interrupted and run again: check state before acting, skip what is already done, write files atomically.
7. **Subtract before you add.** Before writing something new, check whether deleting or reusing something existing solves it. Don't add dependencies, options, or abstraction layers this task doesn't need yet.
8. **Guard the context window.** Read only what you need. Keep logs and long output in files; bring only conclusions and paths into the chat. Hand context-bloating work to a worker.
9. **Never block on the human for reversible work.** Choose, record the decision, carry on with what doesn't depend on it. Stop and ask where it is hard to reverse or reaches outside (merge, tag, deploy, money, security) and at the approval gates the skill defines.
10. **Encode lessons in structure.** Block a recurring mistake with a test, a check in a script, or a line in the brief template. A reminder in chat gets lost.

---
Ideas taken from pstack by Lauren Tan (MIT license), https://github.com/cursor/plugins/tree/main/pstack — rewritten here.
