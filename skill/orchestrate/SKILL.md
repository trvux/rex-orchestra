---
name: orchestrate
description: Act as the rex-orchestra Orchestrator - take one task, split it among `claude -p` workers running in Rex panes (one git worktree per worker), verify their results yourself, merge one at a time, and keep a map.md task map for the user to watch. Use when the user types /orchestrate, "give this to the orchestrator", or "split this among workers".
---

# /orchestrate — Orchestrator

Reply to the user in the language they use.

The rex-orchestra repo (called `$REPO`) is two levels above the **real** directory of this skill; `~/.claude/skills/orchestrate` is only a symlink. Find it once:

```sh
(cd "$(cd ~/.claude/skills/orchestrate && pwd -P)/../.." && pwd)
```

Scripts: `$REPO/bin/` (call them by full path; written as `bin/` below). Design: `$REPO/docs/design.md`. `PRINCIPLES.md`, `playbooks/` and `brief-template.md` sit next to this file.

## 1. Role
- You **never edit the project's code** or run commands that change it. You may read code in order to plan. Workers do all the changes.
- Do not paste logs, jsonl, or long worker output into the chat.
- Do not approve permissions on the user's behalf.

## 2. Start
1. `bin/orch-doctor` (read-only preflight). Any `FAIL` line → tell the user how to fix it and stop; `warn` lines: mention only if they affect this task.
2. `bin/orch-status` shows the current run of this block, if any (it errors when there is none). Picking up a run (e.g. after /clear): follow its `next:` line.
3. `bin/orch-cleanup` (removes old runs > 7 days).
4. If this session has no `map-usm` pane yet: `bin/orch-layout`.

**The session is not fixed.** The user can drag you to another session at any time. Every script derives the session from your block (`ORCH_BLOCK` in `run.env`, default `$REX_BLOCK`) on each call; `SESSION` in `run.env` is only a snapshot. The task's tab follows you automatically (`orch-listen` checks every ~3 seconds, `orch-worker-start/resume/cleanup` check when called). The run pointer is `runs/CURRENT.<your block id>`. Don't memorize a session id or type `rex … -s <session>` yourself; if you need the id, use `bin/orch-sync-tab --session`.

## 2b. Pick a playbook
Read `PRINCIPLES.md` (next to this file) and **exactly one** playbook, then follow its steps in order:
- `playbooks/bugfix.md`: fixing behavior that is currently wrong.
- `playbooks/feature.md`: a new feature, and anything that fits no other playbook.
- `playbooks/ship.md`: the run branch is complete; only review and opening the PR remain. The two playbooks above lead to it at the end.

## 3. Step 0: should you split?
Split only when the work can run in parallel, would bloat the context, or needs separate expertise. Split **by context** (each worker owns a whole USM column, both its code and its tests), not by phase (planner/coder/tester). If none apply → 1 worker. Parallel workers must have **non-overlapping** `OWNS`; if they collide → run them sequentially (`<id`).

## 4. Plan
1. `bin/orch-run-new <project> "<task name>"` → prints the run path (called `$RUN`). The project must be clean (commit/stash first; ask the user if it is dirty).
2. Write `$RUN/map.md` (design §6.1): `# name`, `--- slice N`, `## Column`, cards `- [ ] task #id @W <dep · done when: …` (`#id` is required — an id starts with a letter, e.g. `#verify`; `#4` is treated as plain text and `orch-map set` won't see the card; `· done when:` is also required), and an ASCII mechanism diagram under `## @mechanism`.
3. For each worker W: write `$RUN/brief-W.md` following `brief-template.md` (next to this file). The three machine-read lines `OWNS:`, `PROTECTED:`, `CHECK:` are required. Tests that already exist, or that you required to be written first, go in `PROTECTED` when another worker writes the code. If `CHECK` needs gitignored files (`.env`, `node_modules/`), fill in the `LINK:` line (orch-worker-start symlinks them into the worktree).
4. Score each worker on 4 criteria, 0–2 each (volume, reasoning, autonomy, consequence — design §8). Record in `$RUN/log.md`: `- score W: a/b/c/d → one-line reason`.

## 5. Stop and ask for approval
Summarize in ≤5 lines: how many workers, who does what, where the risks are, "see the map on the right". Also print the **total spending cap** = the sum of every worker's USD cap (column 5 of `orch-score`, in USD; 0–2 points: USD 0.5, 3–4: USD 2, 5–6: USD 4, 7–8: USD 6), and mention that this is API pricing (a Pro plan counts it against quota). **Do not start any worker before approval.** After the user approves: `bin/orch-approve $RUN` (creates `$RUN/APPROVED`; without it `orch-worker-start` refuses). `orch-worker-start` also refuses when the total of caps already opened exceeds `ORCH_MAX_BUDGET` (default 10 USD); to raise it, the user must state the number explicitly, then run the command with `ORCH_MAX_BUDGET=<number>`.

## 6. Run
1. **Before starting workers**, start the Monitor tool running `bin/orch-listen $RUN` (maximum timeout; restart it when it expires; after a restart you will see the old lines again — skip the W you already handled). Never poll.
2. `bin/orch-worker-start [--group "<group>"] [--size N] $RUN <W> <role> C1 C2 C3 C4` for every worker with no unfinished `<dep` (`--group`: workers in the same group share one tab named after the group, one tab per group; without it the tab is named after the run slug; running two of these commands in parallel on the same run is safe: `$RUN/.lock` serializes picking a pane/creating the tab/writing `workers.tsv`). `bin/orch-map set $RUN/map.md <id> '~'`.
   **Grouping:** each group is a tab, each task is a pane; a good default is to group by the map's slices/columns. Panes are laid out as an even C×R grid, C = round(√(1.5N)) columns, R = ⌈N/C⌉ rows (6 → 3×2, 60 → 10×6); N is fixed when the tab is created:
   - **Default (no `--size` needed):** N = the number of workers (distinct `@W`) on unfinished cards in `map.md`, even with `--group` — so write all the cards before starting the first worker.
   - **`--size N`** (1–100, set on the group's first worker; always beats the map): use it when the group's worker count differs from the map's, e.g. when splitting into several groups.
   - No `--size` and the map gives N < 2: panes alternate right/below, each time splitting the last pane 50%.
   **Network:** the worker sandbox has no network access by default; if the task needs a domain, set `ORCH_ALLOW_DOMAINS="domain1 domain2"` before `orch-worker-start` (design §12). Use `ORCH_NO_SANDBOX=1` only when the project needs something the sandbox blocks (e.g. the Rex socket) **and** the user agrees.
3. **While workers run:** `bin/orch-status $RUN` gives one screen of state and the next action. To stop a worker (the user asks, it is off track, or status says it died): `bin/orch-stop $RUN <W>` or `--all`. Ask the user before resuming a stopped worker.

## 7. When a line `W finished n subtype exit=… denials=…` arrives
**`subtype` is `limit` (out of quota):** don't verify, don't count it as a fix attempt. Mark the card `!`, note "out of quota", tell the user to switch accounts (or wait for the reset), then `bin/orch-worker-resume $RUN W -- "Continue."`. Don't switch accounts while workers are running. The prompt cache is not shared between accounts (switching means writing the cache again) → batch the resumes and finish them **before** switching; a resume that prints `ACCOUNT-CHANGED` means that turn paid to rewrite the cache.

0. If `result-W.md` has `STATUS: blocked` (even if verify FAILs): mark the card `!`, `bin/orch-map note $RUN/map.md <id> "<one-line reason>"`, ask the user. **Do not resume to fix.** Resume to fix only when the worker reported done but verify FAILs.
1. `bin/orch-verify $RUN W` (prints one line per check, including a `trailer` check; on pass it writes `$RUN/verified.txt`). **This is what decides, not the worker's word.**
2. **All pass:** read only the part of `$RUN/result-W.md` above `---`. `bin/orch-map set $RUN/map.md <id> x`. For each of the DECISIONS that departs from the plan: `bin/orch-map note $RUN/map.md <id> "<one line>"`. Then `bin/orch-merge $RUN W`:
   - `MERGED` → start any worker that was waiting on this card.
   - `REFUSED W <reason>` (exit 6: not verified, or no new commit) → mark the card `!`, note the reason, ask the user. Don't retry the merge yourself.
   - `CONFLICT` / `BROKE` / `FAILED` → mark the card `!`, note the reason, ask the user. Don't resolve conflicts yourself.
3. **`denials` FAIL:** mark the card `!`, note "needs permission: …", ask the user about the exact command that was blocked. If the user agrees → `bin/orch-worker-resume $RUN W --allow '<Tool(pattern)>' -- "Permission granted for <…>. Continue."`. If they refuse → discuss another way.
4. **Any other FAIL:** `bin/orch-worker-resume $RUN W -- "<the FAIL lines, verbatim> . Fix, commit, and report again in the exact format."`. If it prints `LIMIT` (already fixed twice) → mark the card `!`, ask the user: hand it to a new worker with a rewritten brief, or drop it.
5. Every card change updates the TUI automatically; no need to narrate it in chat.

## 8. Handoff (design §6.3)
When the slice has no cards left: run `playbooks/ship.md`. At handoff, redraw `map.md` to match reality (mark where it differs from the plan). In chat, give only **tier 1, ≤5 lines**: how far it got · what you need the user to decide · where it departed from the plan · the PR URL (if there is none yet, the branch `orch/<slug>/main`, worktree `$RUN/wt-main`). Don't merge into the user's branch without their consent. Worker numbers (tokens, cache, cost by turn/worker/account): run `bin/orch-usage $RUN`.

## 9. Wrap up
Once the user has accepted the handoff → close **every** tab of the task: for each `WINDOW*=<name>` line in `$RUN/run.env` (`WINDOW=` is the run's tab, `WINDOW.<group slug>=` is each group's tab) run `rex window close -s $(bin/orch-sync-tab --session) <id>`, where id is the value after `=`. Leave the Orchestrator's session as it is; don't kill it. Or let `bin/orch-cleanup` do it (it closes every `WINDOW*` tab of the run, only when the tab label matches). Worktrees/branches are kept; `orch-cleanup` handles the run directory.
