# Changelog

All notable changes to this project are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed
- The repository is now in English: skill, playbooks and design docs.
- `map.md` keywords are now English: `· done when:`, `--- slice N` and `## @mechanism`. The old Vietnamese keywords are not read.

### Removed
- Internal planning notes, trial reports and the throwaway TUI spike.

## [0.1.0] - 2026-12-10

First public release.

### Added
- `/orchestrate`: one orchestrator splits a job across Claude Code workers in Rex panes, each in its own git worktree.
- Machine verification of every worker (scope, protected files, check command) before merge.
- Independent reviewer; a pull request is opened only after a PASS on the exact commit.
- One-line install from any directory: `bin/orch-install`.
- README, MIT license, contributing guide, issue and pull request templates.
- CI for the tests that do not need Rex.

[Unreleased]: https://github.com/trvux/rex-orchestra/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/trvux/rex-orchestra/releases/tag/v0.1.0
