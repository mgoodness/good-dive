## Agent skills

### Coding standards

Reviewing a change, or writing code in an area whose rules you have not met yet, → `CODING_STANDARDS.md`. It names what tooling already enforces (formatting, warnings-as-errors, coverage floors) so review attention lands on judgement calls only.

### Issue tracker

Issues and specs live as GitHub issues on `mgoodness/good-dive` (accessed via `gh` as `mgoodness`; the doc names the wrapper). See `docs/agents/issue-tracker.md`.

### Triage labels

Default canonical triage labels (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context (`GLOSSARY.md` and `docs/adr/` at the repo root). See `docs/agents/domain.md`.

### Prior art

Check `docs/agents/prior-art.md` before a design decision, a `/triage` recommendation or research; cite the sources you used.

### Live store

Touching persistence, migration or the app's launch path, or about to run any build against real data → `docs/agents/live-store.md`. It holds the store paths, the copy-never-open-in-place repro, and the rule that kept the empty-logbook bug from taking the logbook with it.

### Repo gating

`main` is protected: no direct push, PRs only, squash merge, required `swift test`. The PR title becomes the commit on `main`, so it must read as a Conventional Commit. Settings of record, the bypass decision and the audit commands → `docs/agents/repo-hardening.md`; apply changes with `scripts/apply-repo-hardening.sh`.

**Solo maintainer.** A merge with no review is the normal state here: the owner's merge is the approval, and its diff is what was approved.

### Releases

`main` cuts versions. Never edit a version number, a tag or `CHANGELOG.md` by hand: release-please derives all three from the Conventional Commits on `main`, and the release PR it opens is the only way a `vX.Y.Z` tag should ever appear. The flow, the App credentials and the settings of record → `docs/agents/releases.md`.
