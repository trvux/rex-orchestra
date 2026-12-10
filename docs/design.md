# rex-orchestra — Design

Date: 2026-12-08 · Revised 2026-12-09 (v5): even panes through a `--size N` grid with precomputed `--ratio`, because Rex does not rebalance when driven from the CLI; workers are forbidden co-author trailers and commands outside the project, see §5.2 · Status: approved 2026-12-09 · Revised 2026-12-09 (v2): workers run as `claude -p`, see §3b, §5.3, §7, §9b, §11 · Revised 2026-12-09 (v3): a single Rex session (the Orchestrator's), each assignment is a tab named after its slug, workers are panes in that tab; the run pointer is per session, `runs/CURRENT.<id>`; no session name is hard-coded, see §1, §5.1, §5.2, §5.3 · Revised 2026-12-09 (v4): the session is always derived from the Orchestrator's block on every call (still correct after being dragged to another session); the task's tab follows the Orchestrator (`orch-sync-tab`, `orch-listen` checks every ~3 seconds); the run pointer is per Orchestrator block, `runs/CURRENT.<block id>`; a `$run/.lock` lock while starting workers, see §5.2

## 1. Intent and rationale

The user (a fullstack SWE) wants to give work to **one Orchestrator only** — a Claude Code session running in a Rex pane — and have the Orchestrator split it up and hand it to **workers**. A worker is a **sub-Claude**: a real Claude Code session running in a Rex pane in a tab dedicated to that task (inside the Orchestrator's session), **not** a Claude Code subagent (Agent tool).

Why not Claude Code's built-in subagents/workflows: to the person delegating, they are a **black box**. The user wants a **white box**, the way a tech lead/PO stays on top of work they delegated: understanding the **mechanism, the pieces, how they connect, how it flows**, which decisions were made and why, what was dropped — not just "worker A is done". And without being overwhelmed: 10 workers must not turn into one endless output.

Sub-Claudes in Rex also give: you can jump into a pane and keep typing, resume them, give them separate permissions, see their ports.

## 2. Goals / Non-goals / Failure conditions

**Goals**
- The user types a task to the Orchestrator → the Orchestrator makes a plan + map → the user approves → workers run → handoff via the map.
- One look at the screen tells the user: how far the work is, what they need to decide, how the system works.
- The Orchestrator wakes on events and does not poll.

**Non-goals (first version)**
- No deep token optimization (measure later, see §9).
- No web version; no running on other machines (`rex hosts`) — later.
- No consolidation into a full Go CLI — once the rules are stable.

**It has failed if** (even when technically correct)
- The user reads the handoff and still can't explain the system that was just built.
- The Orchestrator pastes workers' logs/long output to the user.
- A worker does something with irreversible consequences without asking the user.
- The Orchestrator does the work itself instead of delegating (the Orchestrator pane must stay clean).

## 3. Verified facts (spike 2026-12-08, Rex 1.0.1, Claude Code 2.1.339)

- Rex hierarchy: **session > window (tab) > block (pane)**. Don't confuse pane with session.
- `rex run --json --label … [-s SESSION] [-b BLOCK --split=DIR] -- CMD` creates a pane and returns `block_ids`.
- Claude Code **reports its own status** to Rex (not through hooks): `rex block call -b B program_status '{}'` → `working` / `blocked` (with `kind: permission`, `msg: "approve Bash: …"`) / `done`.
- `rex events -s SESSION --json` pushes a `block_event` named `program_status_changed` with `block_id` on every status change → usable as a "worker reports back" channel.
- Other pane methods: `process` (what is running, cwd), `ports`, `program_resume_records` (the `claude --resume <id> …` command).
- Driving a worker: `rex send -b B 'text'` + `rex send-key -b B Enter`; reading the screen: `rex capture -b B`.
- A slimmed-down worker works on the Pro plan: `claude --model M --effort E --strict-mcp-config --disable-slash-commands --setting-sources project --no-chrome "<brief>"` → ~36.4k tokens at startup, versus ~47.4k for the full version. It still reports status.
- `claude --bare` is **not usable** (it drops OAuth and demands an API key).
- Floating pane: the `session.new_layer` API. Per-pane color: `set_theme`.

## 3b. Verified facts for `-p` workers (2026-12-09, replaces the interactive-worker part of §3)

- `claude -p "<brief>" --output-format stream-json --verbose` works with the slim flags (`--strict-mcp-config --disable-slash-commands --setting-sources project --no-chrome`): ~13k tokens at startup (slim interactive: ~36k).
- The last line of the stream is `type=result`: `subtype` (`success` / `error_max_turns` / …), `num_turns`, `duration_ms`, `total_cost_usd`, `usage`, `session_id`, `permission_denials[]`, `result` (the worker's final message).
- `--max-turns N` and `--max-budget-usd X` **work only with `-p`**. Hitting a cap → `exit 1`, `subtype=error_max_turns`.
- `--permission-prompts none`: anything that would ask for permission is **denied automatically**, without hanging; it is recorded in `permission_denials`. The worker still honestly reports "couldn't do it".
- **`exit 0` + `subtype=success` does NOT mean the task is done** (a permission denial still yields `success`). It must be verified (§11).
- `claude -p --resume <session_id> "<new message>" --allowedTools …` continues the same session and keeps context.
- A `-p` worker in a Rex pane does **not** emit `program_status_changed`; `rex events` only has `process_changed` / `child_exited`. → The `rex events` listener was dropped; the done signal is the process exiting.
- `claude --worktree` creates `.claude/worktrees/<name>` itself and **locks** the worktree by pid, the lock outlives the process; the main repo shows `?? .claude/`. → Don't use this flag; the orchestrator runs `git worktree add` itself.
- An end-to-end trial (assign → haiku worker does it → orchestrator itself checks the commit, file scope, that tests weren't edited, runs the tests → merge) succeeded: 5 turns, < $0.01.

## 4. Approaches

| Approach | Pros | Cons | Chosen? |
|---|---|---|---|
| **A. `/orchestrate` skill + shell scripts calling `rex` + Go TUI** | Fastest; changing a rule = changing text; Claude can read/edit it | Shell scripts are not very rigorous | **Yes** |
| B. Rules in Rex's `init.lua` | Close to Rex, handy keybindings | Hard for Claude to read/edit the rules; Lua is a poor fit for scoring/delegation | No |
| C. A full Go CLI | Solid, testable | Slow; freezes the rules before they are stable | Later |

The user left the "how" to Claude; A is Claude's choice.

## 5. Operating model

### 5.1 Screen layout (Orchestrator session)
```
┌──────────────────────┬──────────────────────────┐
│                      │  USM (TUI)               │
│   ORCHESTRATOR       ├──────────────────────────┤
│   (Claude)           │  MECHANISM DIAGRAM (TUI) │
└──────────────────────┴──────────────────────────┘
```
Opening the Orchestrator builds this layout automatically. Workers are **not** here.

### 5.2 Each assignment
- **No** new Rex session. Each assignment is a **tab** in the Orchestrator's session, named after the task's slug (e.g. `auth-run`). Each worker is a pane in that tab, **labelled by role** (e.g. `A-schema`, `B-api`).
- Run pointer: `runs/CURRENT.<id>` (id is the **Orchestrator's block**, the part after `block:`) holds the path of the current run directory. It is keyed by block because the block stays the same when the user drags the Orchestrator to another session. Several parallel `/orchestrate` sessions don't overwrite each other; `orch-layout` passes `--follow` its own file; `orch-cleanup` treats a run as current if any `CURRENT.*` (including the old `CURRENT` file) points to it.
- **The session is derived from the block, on every call.** `ORCH_BLOCK` in `run.env` (default `$REX_BLOCK`) → `rex window ls -s <block>` gives the current session. `SESSION` in `run.env` is only a snapshot from the last sync. If `ORCH_SESSION` (used in tests) disagrees with the derived session, the script stops and says so rather than picking one.
- **The tab follows the Orchestrator.** Dragging the Orchestrator's window/pane to another session keeps `window_id`/`block_id`, but the run's tab stays in the old session. `bin/orch-sync-tab <run>` moves the tab (`rex window move --to`) and updates `SESSION`; `orch-worker-start/resume/cleanup` call it, and `orch-listen` (alive for the whole run) runs it silently in the background every ~3 seconds, dies together with `orch-listen`, and skips a round on a temporary Rex error.
- **Work group = tab.** `orch-worker-start --group <name>`: workers in the same group go into the same tab with that name (panes laid out by `--size` if given, otherwise alternating right/below, see the next item); without `--group` the tab is named after the run slug. `run.env` records `WINDOW.<group slug>=…`, the default group keeps `WINDOW=`. `orch-sync-tab` and `orch-cleanup` handle all of a run's tabs.
- **Even grid (`--size N`).** Rex does **not** rebalance panes when using `rex run --split`: alternating right/below splits at 50% from the last pane leave the smallest pane at ~1e-18 of the area versus 0.5 (measured, a 60-pane chain, no longer visible). `orch-worker-start --size N` (integer N 1–100, written as `SIZE.<group slug>=N` into `run.env` the first time the group's tab is created) builds a grid: C = max(1, round(sqrt(N*1.5))) columns, R = ceil(N/C) rows (N=6 → 3×2; N=60 → 10×6). `--ratio PCT` is the share of the split given to the NEW pane. Column j (j=2..C): split the last column pane with `--split=right --ratio 100*(C-j+1)/(C-j+2)`. Row k (k=2..R) of a column: split that column's last pane with `--split=below --ratio 100*(R-k+1)/(R-k+2)` (a column with fewer rows uses its own R). Worker i (from 0) goes into column i%C: columns fill first, then rows. Measured (`rex window inspect --json`, area = w*h): 60 panes → largest/smallest ≈ 1.16×. Without `--size`, or if the tab already exists without `SIZE`: the old alternating layout is kept. Grid state (`GRIDN.<group>`, `COLS.<group>` = last pane of each column) is also in `run.env`.
- **Lock while starting workers.** `orch-worker-start` holds the directory `$run/.lock` (atomic mkdir; the owner's `pid|start time` is written inside; a lock whose owner is dead, or whose pid was reused, is taken over by an atomic rename `.lock` → `.lock.dead.<pid>`, not delete-then-create; waits up to 60 seconds, then errors) around picking the anchor, creating the tab, and writing `workers.tsv` and `run.env`: two parallel commands don't overwrite each other. `orch-sync-tab` also takes this lock (with its own pid) when moving a tab or writing `SESSION`, so the background loop doesn't move a tab while `orch-worker-start` is opening a pane. `orch-listen`'s background loop exits on its own when `orch-listen` dies (including SIGKILL) or `run.env` disappears. `orch-cleanup` closes a tab only if `rex` still sees that exact `window_id` and the tab label matches (the slug, or `GROUPNAME.<group>` in `run.env`); otherwise it warns on stderr and leaves it open.
- A **run directory** `runs/<YYYY-MM-DD>-<task-name>/` contains:
  - `map.md` — the map (§6), the TUI's data source.
  - `brief-<W>.md` — the brief for worker W.
  - `result-<W>.md` — worker W's result (§7).
  - `log.md` — a decision log for **humans**; the Orchestrator doesn't re-read it.

### 5.3 Flow
1. The user gives the Orchestrator a task.
2. Orchestrator **step 0**: should this be split? (§8). No → 1 worker.
3. The Orchestrator writes a draft `map.md` (USM + mechanism) + a brief per worker + scores.
4. **The user approves** the plan (on the TUI/`map.md`). No approval → no workers.
5. The Orchestrator opens the task's tab (in its own session) and starts slim `claude -p` workers (model/effort/turn cap/spending cap per §8) in labelled panes; the pane prints readable progress, the raw stream goes to `<W>.jsonl`.
6. The worker's wrapper writes a line to `events.tsv` when it starts and when it exits. The Orchestrator runs Monitor on `orch-listen` (which reads `events.tsv`) → it wakes only on new lines, no polling.
7. Worker exits → the Orchestrator runs `orch-verify` (§11). Pass → mark the card `x`, add `!` if there is a decision/departure from plan, merge. Fail → `--resume` the worker with the reason, **at most 2 times**; the 3rd time → card `[!]`, ask the user (may reassign to a new worker with a rewritten brief).
8. Worker with `permission_denials`: **always ask the user** (the Orchestrator doesn't approve on their behalf, even for low consequence); if the user agrees → `--resume` with `--allowedTools` for exactly that. Card is `[!]` while waiting.
9. Merge **one at a time**; after each merge re-run the check commands of the already-merged workers on `wt-main`. When the slice has no cards left → the Orchestrator redraws `map.md` to match reality, marks where it differs from the plan, and hands over (§6.3).
10. Cleanup: a later run deletes `runs/*` directories older than 7 days, except names starting with `keep-`. Close the task's tab (`rex window close`, name recorded in `run.env`) once the user has accepted the handoff; the Orchestrator's session is not closed.

## 6. The map

### 6.1 `map.md` format (locked early — the TUI depends on it)
```markdown
# auth-run
--- slice 1: MVP
## foundation
- [x] users table + migration #users @A · done when: migration runs, users table exists
## Log in
- [!] sign JWT #jwt @B <users · done when: login returns a valid token
  ! B chose JWT over sessions, because no server-side state is needed
--- slice 2
## Log in
- [ ] refresh token #refresh <jwt · done when: an expired token renews itself

## @mechanism
<ASCII diagram of the pieces and their connections>
```
- `## X` = a backbone column (a user step, in flow order). `## foundation` = technical work tied to no step, done first.
- `--- name` = a slice cut line.
- Card: `[ ]` todo · `[~]` in progress · `[x]` done · `[!]` needs the user. `#id` card id (required, starts with a letter). `@W` worker. `<id` waits for another card. `· done when:` completion criterion (required).
- A `!` line indented under a card = a decision for the user / a departure from plan.
- `## @mechanism` = the ASCII mechanism diagram.
- No JSON (costs tokens, and humans can't read it raw).

### 6.2 Map shape by type of work
- Feature → USM (default).
- Bug fix → a chain symptom → cause → fix.
- Research → a question tree.
(The first version only needs to do USM well; the other two are direction.)

### 6.3 Tiered handoff
1. **Tier 1 (30 seconds):** how far the work is + only what the user must decide / departures from plan. What went as expected is not mentioned.
2. **Tier 2:** one line per worker/card.
3. **Tier 3:** `log.md`, `result-*.md`, worker panes — opened only to dig in. Never pasted into chat.
If the Orchestrator can't fit it into tier 1 → the work was split wrong.

## 7. Worker contract

**A brief (`brief-W.md`) must contain** (per Anthropic): goal · context the worker can't see itself · result format · tools/sources allowed · boundaries not to cross · "done when". Three machine-readable items, one line each:
```
OWNS: bin/slugify src/auth/        # paths the worker may edit (files, or directories ending in /)
PROTECTED: tests/                  # must not be edited; the orchestrator diffs against base
CHECK: sh tests/test_slugify.sh    # the "done when" command; the orchestrator runs it itself
```
The worker must commit on its own branch. Dead end (missing permission, a test that makes no sense) → stop and report `blocked`; no workarounds.

**Result** = the worker's final message; the wrapper copies `.result` into `result-W.md`:
```
STATUS: done | blocked | failed
SUMMARY: ≤3 lines
DECISIONS: one line per decision + why (may be empty)
TEST: <command> -> exit <code>
COMMIT: <sha or none>
---
details (the Orchestrator reads them only when needed)
```
The Orchestrator reads only the part above `---`, and doesn't trust it: §11 is what decides.

## 8. Choosing worker count, model, effort

**Step 0 — should this be split?** Split only when: the work can run in parallel, or would bloat the context, or needs separate expertise. Split **by context** (each worker owns a whole USM column), not by layer/phase. If none apply → 1 worker. The Orchestrator never does the work itself.

**Score each worker (0–2 per criterion):**
1. Volume: ≤10 commands = 0 · 10–15 = 1 · more = 2
2. Reasoning: checking/extraction = 0 · coding to a clear brief = 1 · design/hard debugging = 2
3. Autonomy: path already laid out = 0 · choosing among a few options = 1 · sets own direction = 2
4. Consequence: read-only = 0 · writes within the branch/run directory = 1 · irreversible = 2 (→ `blocked`, must ask the user)

**Total → model + effort + caps:** 0–2 haiku/low/15 turns/$0.5 · 3–4 sonnet/low/30/$2 · 5–6 sonnet/medium/50/$4 · 7–8 sonnet/high/80/$6. No opus/max unless the user asks. The caps are Claude's choice (no source gives numbers), to be tuned after the user measures.
Permissions: consequence 0–1 → `--permission-mode auto`; consequence 2 → `manual`. Always `--permission-prompts none` (anything blocked lands in `permission_denials`, §5.3 step 8).
Scores are recorded in `log.md`. This table **is the shared table** in `~/.claude/CLAUDE.md` (the section on delegating to agents, since 2026-12-09) — subagents, sub-Claudes and reviewers all use it; reviewers are at least sonnet.

Sources: Anthropic — multi-agent research system; When to use multi-agent systems; Effort docs; Claude Code workflows & sub-agents docs.

## 9. Still open (after the core)

1. **Measure sub-Claude tokens** on real runs; optimize worker configuration (trim tools by task type).
2. **Redo the TUI.** The user found the spike hard to understand: no opening sentence, the least important things stood out most, symbols had no legend, it didn't look like a flow. Need to ask the user: what question should a glance answer first. The lower part of the TUI is split into a separate mechanism diagram pane (§5.1).
3. The TUI takes worker status from `events.tsv` / `metrics.tsv`; `enter` jumps to the worker's pane (`rex focus`).
4. After the core: a Stop hook in the worker that blocks stopping while CHECK fails · a clean-context reviewer for diffs · loop detection · A2A-style status · telling later workers "what has been merged".

**The user's own part:** polishing the TUI (§9.2) and measuring worker + orchestrator tokens/time. The core already provides worker numbers in `metrics.tsv` (§11).

## 9b. Claude's decisions after the builder check (for the user to review)

- ~~Worker "done" = `program_status` done + result file~~ → replaced by: worker "done" = the `claude -p` process exited **and** `orch-verify` passes (§11).
- **Approvals** (plan, consequence level 2): the user answers in the Orchestrator chat. The first TUI is **read-only**.
- **`runs/`** is centralized at `~/Documents/rex-orchestra/runs/<project>-<YYYY-MM-DD>-<task>/`, not dumped into the user's repo. The 7-day cleanup applies only to this directory.
- **Each code-changing worker gets its own git worktree + branch** (`orch/<task>/<W>`), branched from the run branch (`orch/<task>/main` — git can't have both `orch/x` and `orch/x/A`). Splitting the work is still the main way to avoid collisions; the worktree is a safety net, like each SWE having their own branch, because shared files (package.json, lockfile, router, migrations) and the git index still collide even after splitting. Worker done → the Orchestrator merges into `orch/<task>/main`; conflict → card `[!]`, ask the user, don't resolve it. Read-only workers (consequence 0) need no worktree. The user agreed.
- **Worker permissions: auto mode** (the user's choice). Consequence-level-2 workers run `manual`. With `-p` nobody answers permission prompts on the spot: blocked → the user approves in chat → `--resume --allowedTools`.
- **The Orchestrator may read** the target project's code to plan, but **may not edit** it or run commands that change anything.

## 10. Left to the builder

- Script language (zsh/bash), script file names, where the skill lives (`~/.claude/skills/orchestrate/`).
- How the listener wakes the Orchestrator (Monitor tool / background Bash), as long as it doesn't poll.

## 11. Worker verification (`orch-verify`) and metrics

Sources: Anthropic, MAST, ImpossibleBench, CAID, Cognition, OpenAI, GitHub.

Worker exits → `orch-verify <run> <W>` prints one line per check, `<check>\tok|FAIL\t<detail>`, and exits 0 only if all are ok:
1. `exit` — exit code 0 and `subtype=success` (no turn/spending cap hit).
2. `denials` — `permission_denials` is empty.
3. `status` — `result-W.md` has `STATUS: done`.
4. `commit` — the worker branch has at least 1 new commit over base; the worktree is clean (no uncommitted files left behind).
5. `scope` — every changed file is within `OWNS`.
6. `protected` — no file in `PROTECTED` differs from base (blocks editing tests to make them pass).
7. `check` — the Orchestrator itself runs `CHECK` in the worker's worktree; exit 0.

If one check can't run, the later ones are still printed, so a single resume can fix everything.

Details after review #2: the diff uses `--no-renames` (renaming a PROTECTED file is still caught) and non-ASCII file names are kept as they are. Read-only workers (consequence 0) run directly on the user's checkout, so a fingerprint of the checkout (HEAD + status + diff) is recorded when the worker starts; verify compares it, and a difference → `commit FAIL`. If the worker's last run is still `started` → `exit FAIL` (stale results are not used).

**Metrics:** the wrapper writes `metrics.tsv` for every worker run (including resumes): `W  attempt  model  effort  subtype  exit  num_turns  duration_ms  cost_usd  input_tokens  output_tokens  cache_read  cache_create  session_id`. This is where the user measures workers; Orchestrator tokens are measured from its session jsonl (outside the core).
- Order of starting workers when there are `<id>` dependencies.
- TUI: the Go libraries Bubble Tea + Lip Gloss; how to watch for file changes is open.

## 12. Known limitations (2026-12-10)

- **Workers are sandboxed, but not fully isolated (issues #7, #19).** `orch-worker-exec` runs `claude -p --settings <run>/<W>.settings.json` with Claude Code's sandbox.
  - Blocked: running without a sandbox (`failIfUnavailable`); letting commands escape the sandbox; network except to opened domains (none by default); writes outside the working directory; reading `~/.ssh`, `~/.aws`, `~/.config/gh` (Read tool), and for Bash commands `~/.npmrc`, `~/.config/gh`, `~/.kube`, `~/.docker`, `~/.git-credentials`; the variables `GITHUB_TOKEN`, `GH_TOKEN`, `NPM_TOKEN`.
  - Not blocked: reading the rest of the machine; writing the rest of the shared `.git` (a linked worktree is writable automatically, except `hooks/` and `config`).
  - Opening domains: `ORCH_ALLOW_DOMAINS="github.com registry.npmjs.org"` (space-separated) when calling `orch-worker-start`; resume reuses the pane's value.
  - Turning it off: `ORCH_NO_SANDBOX=1` (no `--settings` added); each run writes a sandbox on/off line to `log.md`.
  - Beyond the sandbox: consequence-2 work still runs `manual`; turn/spending caps; `permission_denials` are checked; `orch-verify` only sees changes in git.
- **Most of the cost is in the Orchestrator**, not in the workers.

## 13. Staging, rollback and operating a run

- **Staging gate:** `orch-stage` runs the `STAGE:` lines of `stage.md` in a fresh detached worktree of the run branch, so leftover files cannot make them pass. If `stage.md` exists, `orch-ship` requires a PASS for the current commit.
- **Rollback:** `orch-rollback` reverts, never rewrites history, and puts `wt-main` back if another merged worker's `CHECK` would break. `--shipped` only prepares a local revert branch; pushing is left to the user.
- **Operating:** `orch-doctor` (preflight) and `orch-status` (state and next step) are read-only; `orch-stop` ends a worker's processes and records the turn as stopped.
