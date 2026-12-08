---
branch: none (not a git repo yet — Task 1 runs git init)
date: 2026-12-09T00:17:43+07:00
status: in-progress
files_touched:
  - ~/Documents/rex-orchestra/docs/design.md
  - ~/Documents/rex-orchestra/docs/superpowers/plans/2026-12-09-rex-orchestra-core.md
  - ~/Documents/rex-orchestra/spike-tui/ (throwaway spike: main.go, map.md, go.mod, maptui)
  - ~/.claude/CLAUDE.md (section "Giao việc cho agent" replaced old 4-criteria table)
  - ~/.claude/hooks/check-agent-params.sh (deleted and rebuilt)
  - ~/.claude/projects/-Users-vux-Documents/memory/project-rex-orchestra.md
---

# Handoff — rex-orchestra design and plan ready — 2026-12-09

## Where things stand
Design is approved by the user (`docs/design.md`). Core implementation plan is written (`docs/superpowers/plans/2026-12-09-rex-orchestra-core.md`, 10 tasks). No product code written yet. User is opening a new session to execute the plan.

## What changed
- `docs/design.md`: full design, status "đã duyệt 2026-12-09". §9b holds Claude's calls after builder check (done = status done + result file; approval in chat; runs/ central; worktree per worker; auto mode, manual for consequence 2). §8 now points to the shared table in `~/.claude/CLAUDE.md`.
- Plan: tests run on **real Rex** with sessions labelled `orchtest-*`, killed by EXIT trap; workers in tests are `tests/fake-worker` emitting OSC 7501 (no Claude tokens). `#id` token added to map.md cards.
- `~/.claude/CLAUDE.md`: old self-made 4-criteria table replaced by "Giao việc cho agent" (step 0, khối lượng/suy luận/tự quyết/hậu quả, hậu quả 2 → ask user, reviewer min sonnet). Backup: `~/.claude/CLAUDE.md.bak-2026-12-09`.
- Hook rebuilt: blocks missing model/effort, effort max, haiku when description/prompt mentions review. Tested 6 cases OK. Old copy: scratchpad (ephemeral).
- Spike TUI `spike-tui/` — user said it was hard to understand. Throwaway; reuse only its parse logic (Task 2).
- Leftover test panes from the spike still open in the user's `explore-rex` session (tab `workers`: worker-claude, dev-server python :8765, worker-perm, worker-lean; pane `map-view`). Offer to close them.

## Decisions and why
- Execution method: **Claude implements natively with TDD; fresh-context reviewer only at 2 checkpoints** (after Task 3 — map.md format everything depends on; and at the end), reviewer gets diff + design only, model per shared table (min sonnet). Why: sources say ask for evidence + reviewer must be clean context; per-task subagents ≈21 fresh contexts vs 3. User asked for cheap+fast+good. User has not explicitly confirmed this method yet — confirm in one line, then go.
- Order: core first → measure sub-Claude tokens on real runs → redo TUI (user agreed).
- Data files markdown/TSV, never JSON (user: JSON costs tokens).
- Layout: Orchestrator left; right column = USM TUI top, mechanism diagram bottom.

## Ruled out
- `claude --bare` for workers: drops OAuth login ("Not logged in"), unusable on Pro.
- Polling worker status: user rejected cost; `rex events` push works (verified `program_status_changed` events, states working/blocked(kind=permission,msg)/done).
- Stub `rex` in tests: user wants real Rex + cleanup.
- Separate scoring tables per agent kind: one shared table instead.
- Luật in Rex `init.lua` (approach B) and full Go CLI now (approach C, later).
- `--permission-mode default` is not a listed value; use `auto` / `manual`.
- `rex block call -b <block>` for a block in another session fails ("block target not found") — must pass `-s <session>`.
- Claude reports `done` after every turn, so `done` alone ≠ finished.

## Blockers
- User has not yet answered what the TUI should answer first (deferred to the TUI redo, not blocking core).

## Next step
In a new session in `~/Documents/rex-orchestra`: read `docs/design.md` and the plan, confirm with the user the execution method above in one line, then start Task 1 (git init, `.gitignore`, `tests/lib.sh`, `tests/fake-worker`, `tests/run.sh`, failing `tests/test_score.sh`, then `bin/orch-score`).
