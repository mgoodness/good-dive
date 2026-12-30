# Repo hardening: what gates `main`

`main` is protected by the `protect-main` repository ruleset
([`.github/rulesets/protect-main.json`](../../.github/rulesets/protect-main.json)),
applied by [`scripts/apply-repo-hardening.sh`](../../scripts/apply-repo-hardening.sh).
Before #131 every guarantee the CI work built was advisory: a PR could merge red
and a direct push could bypass it. This file is the settings of record and the
rules an agent follows because of them.

## What the ruleset enforces

| Rule | Effect |
| --- | --- |
| `pull_request` | Changes reach `main` through a PR; 0 approving reviews (solo maintainer), stale reviews dismissed, unresolved threads block |
| `required_status_checks` | The `swift test` check (GitHub Actions, integration `15368`) must pass, and the PR branch must be current with `main` (`strict_required_status_checks_policy`) |
| `required_linear_history` | One commit per PR; squash only, which the repo's merge settings also allow |
| `non_fast_forward` | No force-push to `main` |
| `deletion` | `main` cannot be deleted |

**Bypass list: empty, deliberately.** Rulesets carry no implicit admin
exemption, so `bypass_actors: []` binds the owner too. The release-please App
gets no entry either ([releases.md](releases.md)): `required_approving_review_count`
is 0, but `require_extra_approval_for_unattributed_changes` is `true` — a server
default this JSON does not set — so a bot-authored release PR waits for one human
approval. That click is the deliberate cost of keeping the bypass list empty: a
`bypass_actors` entry would let the App merge red as well as skip the click. If a
future bot's PRs land in `action_required`, the fix is the App token and the
fork-PR approval policy, never a bypass. Re-read the `repo-hardening` skill §1
before adding one.

## Merge settings (repo-level, beside the ruleset)

- Squash merge is the only method (`allow_merge_commit=false`,
  `allow_rebase_merge=false`), so history is one commit per PR.
- `delete_branch_on_merge=true`: merged head branches go away with the merge.
- `allow_auto_merge=true`: required by the Dependabot auto-merge workflow.
- `squash_merge_commit_title=PR_TITLE`, `squash_merge_commit_message=COMMIT_MESSAGES`.

**Consequence: the PR title is the squash commit's subject on `main`**, with
GitHub's `(#N)` appended. Write it as a
Conventional Commit (`fix(import): …`, `docs(adr): …`), because that subject is
what release-please reads to decide the next version ([releases.md](releases.md)),
and the `pr-title` job in `ci.yml` rejects a title that is not one. A PR body
still explains the change; the title is the durable record.

Immutable releases are on: a published release locks its tag and assets, so a
workflow cannot attach them to a live release. release-please therefore publishes
each release as a draft with `force-tag-creation` ([releases.md](releases.md)) —
the tag exists immediately, the notes stay editable, and whatever attaches
assets does it before the maintainer publishes.

## Automation

- `.github/dependabot.yml` watches the pinned GitHub Actions SHAs, weekly, with
  a 7-day cooldown and one grouped PR. Swift packages are absent on purpose:
  every dependency in `Packages/*/Package.swift` is a local `path:` reference
  with no version, so there is nothing to update; add the `swift` entry in the
  same change as the first external package.
- `.github/workflows/dependabot-auto-merge.yml` requests auto-merge for
  **patch-level** updates only. Minor and major bumps wait for a human: a major
  action bump is a real compatibility question. This is safe only because the
  ruleset above requires `swift test`.
- **A docs-only PR skips the Swift runners.** The `changes` job in `ci.yml`
  compares the PR against its base: a change touching only `docs/`,
  `README.md`, `CHANGELOG.md`, `SPEC.md`, `AGENTS.md`, `GLOSSARY.md`,
  `CODING_STANDARDS.md`, `.codespellrc` or `.github/rulesets/` does not build
  the app. This is not a bypass of the required check: `swift test` still
  reports on every PR and passes a `skipped` runner, the allowlist is
  docs-only so any unexpected path runs the full suites, a failure in
  `changes` itself fails the check, and a push to `main` always runs
  everything. `pr-title`, `version agreement` and `release-scripts` run on every
  PR regardless.
  What it trades away is narrow and worth saying: a docs-only PR no longer
  proves the repo builds.
- Dependabot security updates and vulnerability alerts are on; secret scanning
  and push protection were already on.
- `sha_pinning_required` is on for Actions, since every `uses:` is already a
  commit SHA with a `# vX.Y.Z` comment.

## What an agent does differently

- **Never push to `main`.** It is rejected now, for every identity including
  admin. Work on a branch in a worktree and open a PR.
- **Title the PR as a Conventional Commit** — it becomes the squashed commit.
- **Wait for the run with `scripts/watch-ci.sh <pr>`**, not by polling. A PR that
  changes only docs skips the Swift runners and finishes in under a minute;
  anything else runs the two-runner `swift test` and takes several.
- **Do not add a bypass** to unblock yourself. A red PR staying red is the
  feature.

## Auditing the settings

```sh
repo=$(gh-personal repo view --json nameWithOwner --jq .nameWithOwner)  # personal account, not EMU
gh-personal api "repos/${repo}/rules/branches/main"                     # effective rules
gh-personal api "repos/${repo}/rulesets/<id>" --jq .bypass_actors
gh-personal api "repos/${repo}" --jq '{allow_merge_commit,allow_squash_merge,allow_rebase_merge,allow_auto_merge,delete_branch_on_merge}'
gh-personal api "repos/${repo}/immutable-releases" --jq .enabled
scripts/apply-repo-hardening.sh --dry-run                              # what the script would change
```
