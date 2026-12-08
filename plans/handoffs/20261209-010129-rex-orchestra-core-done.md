---
branch: main
date: 2026-12-09T01:01:29+07:00
status: complete
files_touched:
  - docs/design.md (v2: headless workers, §3b, §5.3, §7, §8, §9b, §11)
  - docs/superpowers/plans/2026-12-09-rex-orchestra-core.md (v2, 11 tasks)
  - docs/trial-2026-12-09.md
  - bin/ (orch-score, orch-run-new, orch-worker-start, orch-worker-exec, orch-worker-resume, orch-listen, orch-verify, orch-merge, orch-cleanup, orch-layout, orch-map, orch-install, _orch-common)
  - orchmap/ (Go: mapfmt, view, main, viewcmd)
  - skill/orchestrate/ (SKILL.md, brief-template.md) — symlinked to ~/.claude/skills/orchestrate
  - tests/ (lib.sh, run.sh, fake-claude, 10 test files)
  - reports/Quản lý worker cho orchestrator.md (research), research_notes/ (gitignored)
---

# Handoff — rex-orchestra core done — 2026-12-09

## Where things stand
Core (Tasks 1–11 of plan v2) is built, committed on `main` (local git, no remote), full suite green: `zsh tests/run.sh` → 10 test files + go test PASS, no leftover `orchtest*` Rex sessions. Two fresh-context sonnet reviews done and all confirmed findings fixed. A real trial (2 haiku `claude -p` workers in parallel, Claude playing orchestrator via the scripts) passed end to end: 88 s, verify 7/7 each, sequential merge OK. The user's remaining part: polish the TUI and measure token/time of worker + orchestrator; run a real `/orchestrate` with a separate orchestrator Claude session.

## What changed
- Workers switched from interactive panes to `claude -p … --output-format stream-json` (caps via `--max-turns`/`--max-budget-usd`, `--permission-prompts none`). Lean flags work with `-p`: ~13k startup tokens.
- `rex events` listener dropped: `-p` panes emit no `program_status_changed`. Wake-up is `orch-worker-exec` appending to `<run>/events.tsv`; orchestrator runs Monitor on `bin/orch-listen <run>`.
- `orch-verify` is the acceptance gate (exit, denials, status, commit, scope, protected, check). Brief needs machine lines `OWNS:`, `PROTECTED:`, `CHECK:`.
- Run branch is `orch/<slug>/main` (git cannot hold `orch/x` and `orch/x/A`); worker branch `orch/<slug>/<W>`, worktree `<run>/wt-<W>`.
- `metrics.tsv` per worker run: turns, duration, cost, tokens, session_id — for the user's measurements.
- Trial artifacts still exist: map panes `map-usm`/`map-mech` beside the orchestrator pane in session `rex-orchestra-core`; job session `trial-hai-cong-cu`; trial repo + runs in the scratchpad (`…/scratchpad/trial`, `…/scratchpad/trial-runs`).
- Commit `aac1068` "u" by `a <a@b>` was NOT made by the main session — most likely the review #2 subagent committed working changes despite being told not to edit. Content = intended changes (orch-map, orch-score path, lib.sh). Left as is; user informed.

## Decisions and why
- Permission denials always go to the user; orchestrator never approves (research: relayed agent messages ≠ user approval).
- Max 2 fix resumes per worker, permission-grant resumes not counted (Anthropic best practices: replace after two failed corrections).
- Merge sequential; after each merge re-run CHECK of every merged worker, roll back on break (CAID / interference study). `FAILED` (exit 5) for non-conflict merge refusals.
- Read-only (consequence 0) workers run on the user's checkout; a fingerprint (HEAD+status+diff) taken at start, verify FAILs if it changed.
- Caps per score: 0–2 haiku 15/$0.5 · 3–4 sonnet low 30/$2 · 5–6 medium 50/$4 · 7–8 high 80/$6 — Claude's numbers, no source; tune after measuring.
- Resume command is written to a file and the pane runs `zsh <file>` (interactive zsh history-expands `!`).

## Ruled out
- `claude --worktree` for workers: locks worktree by pid (stays after exit), pollutes repo with `.claude/`.
- `rex events` program_status for `-p` workers: not emitted.
- Treating `exit 0` / `subtype=success` as done: denied runs also report success.
- `rex block ls -A --json`: not allowed; pass a block id to `-s` instead.
- `iconv //TRANSLIT` for slugs on macOS: gives "l`am"; perl NFD used.
- EXIT trap inside a zsh function: fires when the function returns.
- Putting `bin/` on PATH in tests: hid a real PATH bug; tests now call scripts like real use.
- `timeout` on a zsh function: 127; call the script path.

## Blockers
None for the core. Open for the user: TUI polish (known: arrow navigation walks file order incl. foundation column, not the drawn grid — `orchmap/viewcmd.go` clamp/sel); whether to rewrite commit `aac1068`.

## Next step
User: in a Claude pane in Rex, `cd` to a throwaway git repo and type `/orchestrate` with a small 2-part task; approve the plan; then read `<run>/metrics.tsv` and the orchestrator session's jsonl for token/time numbers. To clean up the trial: `rex session kill` the `trial-hai-cong-cu` session and close the `map-usm`/`map-mech` panes (or rerun `bin/orch-layout` later — it is idempotent).
