# Brief for worker <W> — <role>

## Goal
<1–3 sentences: what to build, and who it is for>

## Context you can't see yourself
<settled decisions, interfaces with other workers, project conventions, files to read first>

## Scope (machine-read — keep exactly these 3 lines)
OWNS: <paths you may edit, space-separated; directories end with />
PROTECTED: <paths you must not edit, e.g. tests/ ; leave empty if none>
CHECK: <one shell command; exit 0 means done>
LINK: <optional: gitignored files/directories needed in the worktree, e.g. `.env node_modules/`; orch-worker-start symlinks them in from the project>

## Tools / sources allowed
<commands you may run, docs you may read; no new dependencies unless listed here>

## Boundaries
- Edit only files in OWNS. Don't edit PROTECTED, even if a test looks wrong: stop and report.
- Commit on the current branch when done. No push, no merge.
- Don't put `Co-Authored-By` (or any co-author trailer) in the commit message.
- Permission blocked, information missing, or a test that makes no sense → stop and report `STATUS: blocked`. Don't work around it.

## Done when
`CHECK` exits 0 and the work is committed.

## Result (final message, in exactly this format)
STATUS: done | blocked | failed
SUMMARY: ≤3 lines
DECISIONS: one line per decision + why (may be empty)
TEST: <command> -> exit <code>
COMMIT: <sha or none>
---
<details if needed>
