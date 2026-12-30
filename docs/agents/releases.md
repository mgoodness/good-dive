# Releases: how a version appears

Nothing in this repo is versioned by hand. `.github/workflows/release-please.yml`
runs [release-please](https://github.com/googleapis/release-please) on every push
to `main`; it reads the Conventional Commits that landed and opens one release
PR, and merging that PR is the only thing left for a human to do.

This file is the settings of record, like
[`repo-hardening.md`](repo-hardening.md): if a config value here and
`release-please-config.json` disagree, that is a finding.

## The flow

1. A PR merges into `main`. Its title is the squash commit's subject, so the
   title is what release-please reads and the line it writes into the changelog —
   on a 0.x line a `feat:` and a `fix:` both bump the patch, a breaking change
   bumps the minor.
2. release-please opens (or updates) a single PR titled
   `chore(main): release X.Y.Z` whose diff is `CHANGELOG.md`, the manifest and
   whichever version files the new number actually changes (`version.txt`,
   `MARKETING_VERSION`) — no other file.
3. Merging that PR creates tag `vX.Y.Z` and the GitHub release as a **draft**,
   with the changelog as its body. The tag exists at once (`force-tag-creation`),
   so nothing downstream waits on a publish; the notes are not public yet.
4. The tag fires
   [`.github/workflows/release-macos.yml`](../../.github/workflows/release-macos.yml),
   which builds, ad-hoc signs and verifies the macOS app, attaches
   `GoodDive-<version>.zip` to that draft and writes the install step into its
   notes. It does not publish. See [The macOS zip](#the-macos-zip).
5. Publish the draft when its notes read right — that is the human's decision,
   and the one moment the text can be edited, because immutable releases freeze
   a published release. See [Publishing a release](#publishing-a-release).
6. There is no step 6. A release nobody asked for is a PR title that was not a
   Conventional Commit, which is why `pr-title` is a required check.

## The macOS zip

`release-macos.yml` is the only consumer of a `v*` tag, so it is also what makes
the App-authored push matter: release-please pushes the tag as
`mgoodness-release-please`, and a `GITHUB_TOKEN`-authored tag would never start
the workflow (the loop-trap). It checks out **the tag**, not `main`'s tip, so the
archive carries the version files the release names.

**It never zips what CI builds.** `ci.yml` archives with
`CODE_SIGNING_ALLOWED=NO`, which strips the entitlements, and an unsandboxed
GoodDive reads the stale non-sandboxed store instead of the real container —
[`live-store.md`](live-store.md) records that failure being shipped once. So
`scripts/release-artifact.sh` archives unsigned and then signs explicitly:

```sh
codesign --force --sign - --options runtime \
  --entitlements App/GoodDive/GoodDive.entitlements GoodDive.app
```

That is a sandboxed, hardened, **ad-hoc** signature — the same binary #146
notarises later, with no entitlement change in between.

**It checks the artifact rather than describing the build that made it**, and the
run summary carries the evidence:

| Check | What #148 expects |
| --- | --- |
| `codesign --verify --strict` | valid, and it satisfies its Designated Requirement |
| `codesign -dvvv` | `flags=…(adhoc,runtime)` and `Signature=adhoc`, with no `Authority=` |
| `codesign -d --entitlements :-` | app-sandbox and device-bluetooth, and **no** `icloud-services` |
| `CFBundleShortVersionString` | equal to the tag's version, and to `version.txt` |
| `spctl -a -vvv -t exec` | `rejected`, recorded verbatim; where the runner has assessments disabled, the distribution policy must say not distributable instead |
| the extracted zip | every check again, on the bundle unzipped from the asset, rather than on the directory it was made from |

**The ad-hoc identity is asserted, not assumed.** A build signed with a real
certificate but not notarised fails on a reader's Mac exactly as this one does,
while *looking* verified here, so a `source=` naming an Apple identity fails the
run instead of decorating the summary.

**`spctl` answers for the machine it runs on.** Where Gatekeeper assessments are
disabled (`override=security disabled`), `spctl` accepts anything; the run records
that it could not measure rather than inventing a pass, and then *asserts* the
verdict the machine cannot give — `syspolicy_check distribution` must say
`Adhoc Signed App` and `Notary Ticket Missing`. A runner where neither answers
fails the run: a green release must carry a record that this build is rejected or
not distributable, never a shrug.

**It attaches and stops.** The asset goes on with `gh release upload`, so the
workflow refuses to start when the release is not already a draft — an immutable
release cannot take an asset, and publishing is not this workflow's decision.
`--clobber` lets a re-run replace its own asset instead of failing on it, and a
final check asserts exactly one asset with the version's name and the draft still
a draft. A missing App credential fails the first step, before anything is
built.

**The notes carry the install step.** Gatekeeper refuses the first launch of an
ad-hoc build, so `scripts/release-notes.sh` fences a section at the top of the
body: right-click → **Open**, or
`xattr -dr com.apple.quarantine /Applications/GoodDive.app`. A re-run replaces its
own section instead of growing a second copy — the notes are release-please's
changelog with this section woven in, which is why the section is fenced by
HTML comments. The section goes first because the first release's body is every
commit in the repo's history.

No version file is touched: the archive reads `version.txt` and `MARKETING_VERSION`
and fails when either disagrees with the tag, which is `version agreement` applied
at the one moment it matters. The tags and refusals above are tested without
waiting for a tag — `scripts/release-scripts.tests.sh`, run by the
`release-scripts` job in `ci.yml`.

## Settings of record

| Setting | Value | Why |
| --- | --- | --- |
| `release-type` | `simple` | There is no package manifest to bump: `version.txt` is the strategy's version file, and the manifest, `CHANGELOG.md` and `MARKETING_VERSION` are the rest of the release |
| `packages` | `{".": {"extra-files": […]}}` | One root package, and no `package-name`: a component would make the tag `GoodDive-v1.0.0`, and a `v*` trigger would then never fire (the **tag-trap**) |
| `include-component-in-tag` | `false` | Belt to that brace: the tag is `vX.Y.Z` |
| `initial-version` | `0.1.0` | The first release, see below |
| `bump-minor-pre-major` / `bump-patch-for-minor-pre-major` | `true` | On a 0.x line a `feat:` moves the patch and a breaking change moves the minor, so no commit can reach `1.0.0` by accident — promotion is explicit |
| `.release-please-manifest.json` | `{".": "0.0.0"}` | `0.0.0` is release-please's "no previous release" sentinel: it takes the first version from `initial-version` instead of bumping from the manifest |
| `extra-files` | `App/GoodDive.xcodeproj/project.pbxproj` (generic) | Bumps `MARKETING_VERSION` with the release, so the tag and the build's `CFBundleShortVersionString` cannot drift |
| `version.txt` | `0.1.0` at the repo root | `simple`'s version file, and the one file it will not create: release-please updates it on the release branch only if it is already committed |
| `draft` / `force-tag-creation` | both `true` | A draft keeps the notes editable until they read right, which is the only window immutable releases leave; `force-tag-creation` pushes the tag at creation anyway, so a draft does not defer the tag and a `v*` trigger still fires (the draft-trap). `release-macos.yml` attaches its asset to that draft before anyone publishes |
| token | `mgoodness-release-please` App | A `GITHUB_TOKEN`-authored tag or push cannot trigger another workflow run, so the downstream build never fires and nothing fails (the **loop-trap**). The App token also keeps the release PR out of the "Approve and run" gate |
| changelog source | PR titles | The repo squash-merges with `squash_merge_commit_title=PR_TITLE` ([repo-hardening](repo-hardening.md)), so a PR title is the only durable record. Commit messages inside a branch are deliberately not the source |
| release PR approval | one human click | The ruleset's `require_extra_approval_for_unattributed_changes` (a server default the JSON does not set) makes a bot-authored PR wait for one approval, so every release needs one click. Kept deliberately: a `bypass_actors` entry would also let the App merge red ([repo-hardening](repo-hardening.md)) |

## A 0.x line until v1 is earned

`main` carries the whole v1 specification, but the maintainer's call is that
nothing here is v1 yet: the on-device gates in
[`docs/testing/`](../testing/) — CloudKit production schema deployment
and a smoke test against a physical Peregrine TX — are manual and unrun. So the
first tag is **`v0.1.0`**, the manifest starts at release-please's `0.0.0`
"never released" sentinel, and `initial-version` supplies `0.1.0`.

A 0.x line gets 0.x rules, and they are what stops v1 happening by accident:

- `bump-patch-for-minor-pre-major`: a `feat:` moves the **patch** (0.1.0 →
  0.1.1), not the minor. A finished feature is not a milestone.
- `bump-minor-pre-major`: a `feat!:`/`BREAKING CHANGE` moves the **minor**
  (0.1.x → 0.2.0), not the major.

`MARKETING_VERSION` follows, because the app must not claim a version it has not
shipped: it moved from `1.0` to `0.1.0` with this ticket. The version agreement
check keeps it there.

### Promoting to v1

The one way a tag becomes `v1.0.0` is a **`Release-As: 1.0.0` commit footer** on
a commit in a PR.

```text
chore(release): promote to v1.0.0

Release-As: 1.0.0
```

The footer has to be in a commit *body*: `main` squash-merges with
COMMIT_MESSAGES ([repo-hardening](repo-hardening.md)), so a branch commit's
body reaches the squash commit intact and release-please reads it there. The
release PR that follows then sets the manifest, `version.txt` and
`MARKETING_VERSION` to `1.0.0` together — the tag, the changelog and the build
number agree without an edit. From that release on, the pre-1.0 rules no longer
apply: `feat:` moves the minor and a breaking change the major.

Two things this deliberately is not: nobody edits the manifest or makes a tag by
hand, and nobody re-tags. Immutable releases are on, so a published `v1.0.0` is
permanent — which is exactly why it should not be one stray click away.

## Publishing a release

The release arrives as a draft with the generated changelog as its body, an
install section `release-macos.yml` wrote above it, and `GoodDive-<version>.zip`
among its assets. Read the notes, curate them if they need it (the install section
is fenced by HTML comments, so a later re-run replaces only that section), publish
it:

```sh
gh-personal release list --repo mgoodness/good-dive             # the draft and its tag
gh-personal release view v0.1.0 --repo mgoodness/good-dive      # the generated notes
gh-personal release edit v0.1.0 --repo mgoodness/good-dive \
  --notes-file notes.md --draft=false                           # curate and publish in one call
```

**The first release is the one worth curating.** With no previous tag,
release-please has nothing to bound the range by, so the `0.1.0` body lists every
`feat:` and `fix:` commit in the repo's history — 109 bullets, which is an
accurate record and a poor narrative. A few lines of opening above the generated
list, saying what the v1 baseline is, is what the draft exists for. Later
releases cover a handful of commits and can be published as generated.

Two rules: do not publish a release nobody asked for, and do not hand-edit
`CHANGELOG.md` to match — the release PR regenerates the file, while the draft's
body is the surface that survives.

Write the summary from what the release ships, not from [`SPEC.md`](../../SPEC.md)'s
full scope: README's [Status](../../README.md#status) and
[What it does](../../README.md#what-it-does) carry the split between shipped,
shipped-but-hidden and post-v1, and they move whenever a feature is hidden or deferred.

## `MARKETING_VERSION` follows the tag, mechanically

Both `MARKETING_VERSION` lines in `project.pbxproj` end in
`// x-release-please-version`. That marker is what release-please's generic
updater matches, so the release PR rewrites them to the released version:

```text
MARKETING_VERSION = 0.1.0; // x-release-please-version
```

`scripts/check-version-agreement.sh` (the `version agreement` CI job) fails when
a `MARKETING_VERSION` line loses its marker, when `version.txt` is missing, and
— once anything has been released — when `version.txt` or `MARKETING_VERSION`
and the last released version disagree.

**Xcode is the weak link**: it regenerates `project.pbxproj` whenever the
project is saved and does not preserve comments it did not write. If the marker
disappears, the bump stops silently — which is why the check looks for the marker
itself, not just the number: a PR that drops it is red immediately, months before
the release it would have broken. The fix is to re-add the marker to both lines;
never to hand-edit the number and leave the marker off.

## One-time setup: the App credentials

Both workflows read the same two repository credentials, and only a human installs an App.
`scripts/setup-release-please-app.sh` is the whole command; run it with
`--dry-run` first to see the two writes it makes:

```sh
scripts/setup-release-please-app.sh --dry-run \
  --key-file op://Private/release-please/mgoodness-release-please.2026-09-01.private-key.pem

scripts/setup-release-please-app.sh \
  --key-file op://Private/release-please/mgoodness-release-please.2026-09-01.private-key.pem
```

It installs the shared `mgoodness-release-please` App on this repo (the browser
step), then sets the variable `RELEASE_PLEASE_APP_CLIENT_ID` and the secret
`RELEASE_PLEASE_APP_PRIVATE_KEY`. Both flags take `op://` references, so the
private key is never pasted, and no secret is committed here — the point of the
shared App (global `AGENTS.md`, Release automation) is that every personal repo
uses the same private key, held in 1Password, not in a repository.

Verify after the first run:

```sh
gh-personal variable list --repo mgoodness/good-dive   # RELEASE_PLEASE_APP_CLIENT_ID
gh-personal secret list --repo mgoodness/good-dive     # RELEASE_PLEASE_APP_PRIVATE_KEY
```

## Checking a release happened

```sh
gh-personal release list --repo mgoodness/good-dive    # the release and its tag
git fetch --tags && git tag --list 'v*'                # v1.x.y from the manifest
gh-personal run list --workflow release-please.yml     # the run that opened it
```

## What an agent does differently

- **Title the PR as a Conventional Commit.** It is the changelog line and the
  version bump; `pr-title` rejects anything else.
- **Never edit the number.** No hand-written `MARKETING_VERSION`, no manifest
  edit, no `git tag`: a version that did not come from the release PR did not
  come from a release-please run.
- **Approve the release PR, do not squash other work into it.** It is regenerated
  from `main` on each push; hand edits to it are lost. The approval is the one
  click `require_extra_approval_for_unattributed_changes` asks for.
- **Leave the draft unpublished.** The tag already exists; publishing is the
  maintainer's decision, not a step to finish a ticket.
- **Do not add a ruleset bypass for it.** A `bypass_actors` entry on the App
  would also let it merge red ([repo-hardening](repo-hardening.md)).
