# rex-orchestra Core Implementation Plan (v2 — headless workers)

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the core of rex-orchestra: an `/orchestrate` skill plus scripts that let an Orchestrator Claude start headless `claude -p` workers in labelled Rex panes of a job session, wake on their exit through `events.tsv`, verify their work independently, merge sequentially, and keep a `map.md` story map that two TUI panes beside the Orchestrator render.

**Architecture:** Small zsh scripts in `bin/` wrap every `rex`/`git`/`claude` call so the skill tells Claude *which script to run*, not how. A Go module `orchmap/` owns the `map.md` format (parse, set status, add note, render USM and mechanism views). Run state is plain text in one run directory per job.

**Tech Stack:** zsh, jq, git worktrees, Rex 1.0.1 CLI, Claude Code 2.1.339 CLI, Go + Bubble Tea v1.3.10 + Lip Gloss v1.1.0.

**Spec:** `docs/design.md` (v2, 2026-12-09) — §3b facts, §5.3 flow, §7 brief/result, §8 scoring, §11 verify. Read before any task.

**Execution:** Claude implements inline with TDD. Fresh-context reviewer (sonnet, diff + design only) at two checkpoints: after Task 3 and after Task 10.

## Global Constraints

- Rex hierarchy: session > window (tab) > block (pane). Never call a pane a session.
- One Rex session per job, labelled with the job slug; each worker pane labelled `<W>-<role>`.
- Runs live in `${ORCH_RUNS:-~/Documents/rex-orchestra/runs}/<project>-<YYYY-MM-DD>-<slug>/`. Never write run files into the target project.
- Worker command (`$ORCH_CLAUDE` overrides `claude`):
  `claude -p "<prompt>" --model M --effort E --max-turns T --max-budget-usd B --permission-mode P --permission-prompts none --strict-mcp-config --disable-slash-commands --setting-sources project --no-chrome --output-format stream-json --verbose [--resume SID] [--allowedTools …]`. Never `--bare`, never `--worktree`.
- Score → `model effort perm turns budget`: 0–2 `haiku low` 15 0.5 · 3–4 `sonnet low` 30 2 · 5–6 `sonnet medium` 50 4 · 7–8 `sonnet high` 80 6; perm `auto`, consequence 2 → `manual`. Never opus/max.
- Worker branch `orch/<slug>/<W>` in worktree `<run>/wt-<W>`, from run branch `orch/<slug>/main` (worktree `<run>/wt-main`; git cannot hold both `orch/x` and `orch/x/A`). Consequence 0 → no worktree, cwd = project, verify skips commit/scope/protected.
- Data files markdown / TSV, never JSON (jsonl from claude is raw log, not our format).
- Worker done = process exited AND `orch-verify` passes. Never trust the worker's own STATUS alone.
- Permission denials → always ask the user. Orchestrator never approves on the user's behalf.
- Max 2 resumes per worker for failed verify; third → card `!`.
- Merge conflict → abort, report, never auto-resolve.
- Cleanup: delete run dirs untouched for 7 days, except `keep-*`.
- No `Co-Authored-By`. Local git only.
- Tests use **real Rex**, sessions labelled `orchtest-*`, killed by an EXIT trap; `rex ls` shows none after `tests/run.sh`.
- Tests never spend tokens: `ORCH_CLAUDE=tests/fake-claude`. Only Task 11 uses real Claude.
- `rex` calls on a block in another session pass `-s <session>`.

## map.md format addition

Optional `#id` token on a card: `- [x] bảng users #users @A · xong khi: …`; `<id` refers to it; `orchmap set/note` address cards by `#id`.

## Review Focus

1. Card with Vietnamese text and no `@W`/`#id`/`· xong khi:` still parses (fields empty).
2. `orchmap set` unknown id → non-zero exit, file byte-identical.
3. `orch-verify` FAILs: worker edited a PROTECTED file; touched a file outside OWNS; exit 0 + `success` but non-empty denials; STATUS done but no commit; CHECK fails in worktree.
4. `orch-listen` ignores lines for W not in `workers.tsv`.
5. Slug `Làm Auth` → `lam-auth` everywhere (session label, dir, branch).
6. `orch-merge` that breaks an earlier worker's CHECK is rolled back.

---

### Task 1: Scaffold, test harness, `orch-score`, `fake-claude`

**Files:** `.gitignore` (`runs/`, `orchmap/orchmap`, `spike-tui/maptui`, `spike-tui/.view.id`, `research_notes/`), `tests/run.sh`, `tests/lib.sh`, `tests/fake-claude`, `bin/orch-score`; tests `tests/test_score.sh`, `tests/test_fake_claude.sh`.

**Interfaces:**
- `bin/orch-score C1 C2 C3 C4` → `<model>\t<effort>\t<perm>\t<turns>\t<budget>`. Exit 2 on bad args.
- `tests/lib.sh`: `assert_eq exp act name`, `assert_contains hay needle name`, `mk_tmp`, `mk_repo` (temp git repo, one commit, echoes path), `rex_cleanup_trap`, `finish` (prints totals, exit 1 if any fail).
- `tests/fake-claude [claude args…]`: appends its argv (one line, args tab-joined) to `$FAKE_ARGS_LOG` if set; sources `$FAKE_PLAN` (sh) in cwd if set — the plan may do git work and set `FAKE_SUBTYPE` (default `success`), `FAKE_EXIT` (0), `FAKE_RESULT` (default `STATUS: done`), `FAKE_DENIALS` (JSON array, default `[]`), `FAKE_SLEEP` (0); prints a `system/init` line, one `assistant` line, then a `result` line with `session_id` (`fake-<random>` or the `--resume` value), `num_turns 3`, `duration_ms 1234`, `total_cost_usd 0.01`, `usage` tokens; exits `FAKE_EXIT`.
- `tests/run.sh`: runs `tests/test_*.sh`, `PASS/FAIL <file>`, plus `go test ./...` in `orchmap/` if present; non-zero if any fail.

- [ ] Step 1: `git init`, `.gitignore`.
- [ ] Step 2: failing `test_score.sh` — rows: `0 0 0 0`→`haiku low auto 15 0.5`; `1 1 0 0`→haiku; `1 1 1 0`→`sonnet low auto 30 2`; `2 2 0 0`→sonnet low; `2 2 1 0`→`sonnet medium auto 50 4`; `2 2 1 1`→sonnet medium; `2 2 2 1`→`sonnet high auto 80 6`; `2 2 2 2`→`sonnet high manual 80 6`; `0 0 0 2`→`haiku low manual 15 0.5`; `3 0 0 0` exit 2; `1 1` exit 2.
- [ ] Step 3: run → FAIL. Step 4: implement all. `test_fake_claude.sh`: output's last line `jq -r .type` = `result`; `FAKE_SUBTYPE=error_max_turns FAKE_EXIT=1` → exit 1 and subtype in output; `--resume abc` → `session_id` `abc`; args logged.
- [ ] Step 5: PASS. Step 6: commit `feat: scaffold, test harness, orch-score, fake-claude`.

### Task 2: `orchmap` — parse, set, note

**Files:** `orchmap/go.mod`, `orchmap/mapfmt/mapfmt.go`, `orchmap/mapfmt/mapfmt_test.go`, `orchmap/mapfmt/testdata/full.md` (from `spike-tui/map.md` + `#users`, `#jwt`), `orchmap/main.go`. Port `spike-tui/main.go` `parse()`.

**Interfaces:**
```go
type Card struct { Status rune; ID, Text, Worker, Dep, Done string; Notes []string; Slice int; Line int }
type Column struct { Name string; Cards []*Card }
type Map struct { Title string; Slices []string; Cols []*Column; Mech []string }
func Parse(r io.Reader) (*Map, error)
func SetStatus(src []byte, id string, status rune) ([]byte, error) // ErrNoCard, ErrBadStatus (status not in " ~x!")
func AddNote(src []byte, id string, note string) ([]byte, error)   // "  ! <note>" after card and its notes
```
`## @<anything>` except `## @workers` starts the mechanism section; `## @workers` ignored. CLI `orchmap set <map> <id> <status>`, `orchmap note <map> <id> <text>`: atomic rewrite (temp + rename); exit 1, file untouched on error.

- [ ] Step 1: failing tests `TestParseFull` (title `auth-run`, slices `lát 1: MVP`,`lát 2`, columns in order, `#jwt` status `!` worker `B` dep `users` done `login trả token hợp lệ` one note, slice 0; `refresh token` slice 1; Mech non-empty), `TestParseBareCard`, `TestSetStatus` (only that line changes), `TestSetStatusUnknown`, `TestSetStatusBad`, `TestAddNote`.
- [ ] Step 2: FAIL. Step 3: implement. Step 4: PASS + CLI unknown id exit 1. Step 5: commit `feat(orchmap): map.md parser, set, note`.

### Task 3: `orchmap view` — USM and mechanism panes (functional, polish is user's)

**Files:** `orchmap/view/view.go`, `orchmap/view/view_test.go`, `orchmap/main.go`.

**Interfaces:** `Render(m *mapfmt.Map, mode string, width int, sel string) string`; CLI `orchmap view --mode usm|mech --follow <CURRENT> [--once] [--width N]`. `--follow` file holds the active map path; re-read every 500 ms. Missing/empty → `Chưa có việc nào đang chạy.` usm: port spike grid + card detail + CẦN MÀY box, drop `@workers` and `m` toggle, fix empty-cell width bug. mech: `SƠ ĐỒ CƠ CHẾ` + Mech lines.

- [ ] Step 1: failing tests: usm has `ĐĂNG NHẬP`, `CẦN MÀY`, `ký JWT`, every line display width ≤ width; mech has `SƠ ĐỒ CƠ CHẾ` and `Middleware JWT`; nil map → placeholder.
- [ ] Step 2–4: FAIL → implement (Bubble Tea, keys arrows/hjkl, q) → PASS; manual `--once` prints grid.
- [ ] Step 5: commit `feat(orchmap): usm and mechanism views`.
- [ ] **Checkpoint review #1** (sonnet, fresh context, diff of Tasks 1–3 + design §6.1).

### Task 4: `orch-run-new`

**Files:** `bin/orch-run-new`, `bin/_orch-common`; test `tests/test_run_new.sh`.

**Interfaces:** `_orch-common`: `orch_runs_root`, `orch_slug` (lowercase, strip Vietnamese diacritics incl. đ→d, non-alnum → `-`, squeeze, trim), `orch_env_get <run> <KEY>`, `orch_brief_field <brief> <KEY>` (value after `KEY:` on its line, trimmed, comment `#…` removed). `bin/orch-run-new <project> <title>` → prints run dir; slug; dir `<root>/<basename>-<date>-<slug>` (exists → exit 1); project must be a clean git repo (else exit 1, nothing created); branch `orch/<slug>` + worktree `<run>/wt-main`; files `map.md` (`# <slug>\n--- lát 1\n\n## @cơ chế\n`), `log.md`, `workers.tsv`, `events.tsv`, `metrics.tsv` (header line); `rex new <slug> --json --cwd <project>` → `run.env` (`SESSION`, `SHELL_BLOCK`, `PROJECT`, `SLUG`, `BRANCH`, `BASE`=commit of HEAD); writes path to `<root>/CURRENT`.

- [ ] Step 1: failing test (title `orchtest Làm Auth`, `ORCH_RUNS` temp): path ends `-orchtest-lam-auth`; session listed by `rex ls`; branch + `wt-main` exist; `CURRENT` = path; dirty repo → exit 1 + no dir; same title again → exit 1.
- [ ] Step 2–4: FAIL → implement → PASS. Step 5: commit `feat: orch-run-new`.

### Task 5: `orch-worker-start` + `orch-worker-exec`

**Files:** `bin/orch-worker-start`, `bin/orch-worker-exec`; test `tests/test_worker.sh`.

**Interfaces:**
- `orch-worker-exec <run> <W> [--resume SID] [--allow TOOL]… -- <prompt>`: reads model/effort/perm/turns/budget/cwd from `workers.tsv`; `n` = previous runs of W + 1; appends `events.tsv` `<W>\tstarted\t<n>`; runs the worker command in cwd, `tee`s stream to `<run>/<W>.<n>.jsonl`, prints a readable line per tool call / assistant text (jq) to the pane; on exit: `result-<W>.md` ← `.result` of the result line (empty → `STATUS: failed\nSUMMARY: không có dòng result`); append `metrics.tsv` row (design §11); append `events.tsv` `<W>\tfinished\t<n>\t<subtype>\texit=<code>\tdenials=<count>`. Then prints `--- xong, pane giữ lại để xem ---`.
- `orch-worker-start <run> <W> <role> C1 C2 C3 C4`: brief `<run>/brief-<W>.md` required (exit 1). Score via `orch-score`. C4>0 → `git worktree add <run>/wt-<W> -b orch/<slug>/<W> orch/<slug>`; else cwd = project, wt `-`. Append `workers.tsv` `<W>\t<block>\t<role>\t<model>\t<effort>\t<perm>\t<turns>\t<budget>\t<cwd>\t<wt or ->`. Open pane: anchor = last worker block or `SHELL_BLOCK`; `rex run -s $SESSION -b <anchor> --split=right --focus=false --json --label <W>-<role> -c <cwd> -- zsh -c '<abs>/orch-worker-exec <run> <W> -- "<prompt>"; exec zsh -i'`. Block id written back into workers.tsv. Log line to `log.md` with score and command flags.
- Prompt: `Mày là worker <W> (<role>). Đọc <run>/brief-<W>.md và làm đúng theo đó. Chỉ sửa file trong <cwd>, commit trên branch hiện tại. Tin nhắn cuối cùng phải đúng khuôn kết quả trong brief.`

- [ ] Step 1: failing test (real rex, fake-claude, `FAKE_PLAN` creating+committing `a.txt`): start A `1 1 1 1` → tsv row `sonnet low auto 30 2`, pane labelled `A-schema` in job session; wait for `events.tsv` `A\tfinished\t1\tsuccess\texit=0\tdenials=0` (≤10 s); `result-A.md` has `STATUS: done`; `metrics.tsv` has A row with cost `0.01`; `A.1.jsonl` exists; fake args contain `--max-turns 30` `--permission-prompts none` and not `--worktree`; wt-A on branch `orch/<slug>/A` with the commit. B `0 0 0 0` → wt `-`, same window. C without brief → exit 1; C `0 0 0 2` → perm `manual`.
- [ ] Step 2–4: FAIL → implement → PASS. Step 5: commit `feat: orch-worker-start, orch-worker-exec`.

### Task 6: `orch-listen` + `orch-worker-resume`

**Files:** `bin/orch-listen`, `bin/orch-worker-resume`; test `tests/test_listen_resume.sh`.

**Interfaces:**
- `orch-listen <run>`: `tail -n +1 -F events.tsv`, passes only lines whose W is in `workers.tsv` (re-read each line), flushes each line. Used under the Monitor tool.
- `orch-worker-resume <run> <W> [--allow TOOL]… -- <message>`: SID = last metrics row of W; count resumes so far = runs of W − 1; ≥ 2 and no `--allow` → print `LIMIT\t<W>` exit 3 (permission grants don't count toward the limit). Else `rex send -s $SESSION -b <block> '<exec cmd with --resume SID …>'` + `rex send-key … Enter`.

- [ ] Step 1: failing test: listen on a run, append lines for A (in tsv) and Z (not) → only A's line out. Resume: after A finished (fake), resume with message → second `finished\t2` event, fake args have `--resume <sid>`; `--allow Write` → args have `--allowedTools Write`; after 2 plain resumes, third → `LIMIT` exit 3.
- [ ] Step 2–4: FAIL → implement → PASS. Step 5: commit `feat: orch-listen, orch-worker-resume`.

### Task 7: `orch-verify`

**Files:** `bin/orch-verify`; test `tests/test_verify.sh`.

**Interfaces:** `orch-verify <run> <W>` prints design §11 checks in order `exit denials status commit scope protected check`, each `<name>\tok|FAIL|skip\t<detail>`; exit 0 iff no FAIL. Inputs: last jsonl result line, `result-<W>.md`, brief fields `OWNS`/`PROTECTED`/`CHECK` (paths ending `/` = prefix), git diff `BASE`..branch, `git status --porcelain` in wt. `check` runs `CHECK` via `zsh -c` in the worker cwd with 300 s timeout. Consequence 0 worker → commit/scope/protected `skip`.

- [ ] Step 1: failing tests, each a fake worker plan: good → all ok exit 0; edits `tests/x` (PROTECTED) → `protected FAIL tests/x`; edits `README` outside OWNS → `scope FAIL README`; `FAKE_DENIALS` non-empty → `denials FAIL 1`; no commit → `commit FAIL`; uncommitted extra file → `commit FAIL dirty`; CHECK `false` → `check FAIL exit=1`; `error_max_turns` → `exit FAIL`.
- [ ] Step 2–4: FAIL → implement → PASS. Step 5: commit `feat: orch-verify`.

### Task 8: `orch-merge` + `orch-cleanup`

**Files:** `bin/orch-merge`, `bin/orch-cleanup`; tests `tests/test_merge.sh`, `tests/test_cleanup.sh`.

**Interfaces:**
- `orch-merge <run> <W>` in `wt-main`: wt `-` → `SKIP\t<W>`. `git merge --no-ff -m "orch: merge <W>" orch/<slug>/<W>`; conflict → abort, `CONFLICT\t<W>\t<files>`, exit 2. Then run CHECK of every worker merged so far (incl. W) in wt-main; any fails → `git reset --hard HEAD~1` (undo this merge), `BROKE\t<W>\t<other W>`, exit 4. Else `MERGED\t<W>`, record W in `merged.txt`. Log line each case.
- `orch-cleanup`: as v1 (7 days, `keep-*`, not CURRENT; `worktree remove --force` each `wt-*`, delete dir, `worktree prune`; never delete branches). Also `rex session kill` its SESSION if still alive.

- [ ] Step 1: failing tests: clean A+B merge; same-line conflict → `CONFLICT\tB\tshared.txt`, wt-main clean; B merges cleanly but breaks A's CHECK → `BROKE\tB\tA`, wt-main HEAD = after A merge; cleanup only removes `old-run`.
- [ ] Step 2–4: FAIL → implement → PASS. Step 5: commit `feat: orch-merge, orch-cleanup`.

### Task 9: `orch-layout`

**Files:** `bin/orch-layout`; test `tests/test_layout.sh`.
**Interfaces:** `orch-layout [orch-block]` (default `$REX_BLOCK`): build `orchmap` if missing; close existing `map-usm`/`map-mech` blocks in that session; split right 55% `map-usm` (`orchmap view --mode usm --follow <root>/CURRENT`), below it 40% `map-mech`. Idempotent.
- [ ] Step 1: failing test in session `orchtest-layout`: run twice → exactly one `map-usm`, one `map-mech`, both running orchmap.
- [ ] Step 2–4 → PASS; manual check on the real pane. Step 5: commit `feat: orch-layout`.

### Task 10: `/orchestrate` skill

**Files:** `skill/orchestrate/SKILL.md`, `skill/orchestrate/brief-template.md`, `bin/orch-install` (symlink to `~/.claude/skills/orchestrate`, refuse non-symlink).
SKILL.md rules in order: role (never edit project code) · start (`orch-cleanup`, `orch-layout` if map panes missing) · step 0 split decision (design §8) · plan (`orch-run-new`, `map.md` with `#id` and `· xong khi:`, mechanism, briefs with OWNS/PROTECTED/CHECK, disjoint OWNS across parallel workers; scores in `log.md`) · **stop for user approval** · arm Monitor on `orch-listen` before starting workers · start workers (`<id` deps wait for `x`) · on `finished`: `orch-verify` → ok: read result above `---`, `orchmap set x`, notes for deviations, `orch-merge` (CONFLICT/BROKE → `!` + ask user) · verify FAIL: `orch-worker-resume` with the FAIL lines (≤2), LIMIT → `!` + ask · denials → `!`, ask user, on yes resume with `--allow` · handover tier 1 ≤5 lines, never paste logs · after user accepts: kill job session.
- [ ] Step 1: write files, `bin/orch-install`, symlink exists. Step 2: fresh `claude` lists `/orchestrate`. Step 3: commit `feat: /orchestrate skill`.
- [ ] **Checkpoint review #2** (sonnet, fresh context, full diff + design).

### Task 11: End-to-end trial (real Claude)

**Files:** `docs/trial-2026-12-09.md`.
- [ ] Throwaway repo in scratchpad; `/orchestrate` in a Claude pane in Rex with a 2-part task; approve; watch map panes, worker panes, listener wake-ups, verify, merge.
- [ ] Record: workers chosen, `metrics.tsv` (turns, time, cost, tokens), handover length, problems. Full `tests/run.sh` in background → all PASS. Commit `docs: e2e trial notes`.
