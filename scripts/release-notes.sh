#!/usr/bin/env bash
#
# Put the install instructions into a draft release's notes.
#
#   gh release view vX.Y.Z --json body -q .body \
#     | scripts/release-notes.sh --version X.Y.Z > notes.md
#   gh release edit vX.Y.Z --notes-file notes.md
#
# The body is release-please's changelog, which the release PR regenerates — the
# draft's body is not, so it is the surface these notes go on (releases.md,
# "Publishing a release"). A sandboxed, hardened, ad-hoc-signed build is rejected
# by Gatekeeper on first launch, and a reader who meets that dialog without the
# one-time exception being written down has been failed by the build workflow.
#
# The section is fenced by the two markers below, so annotating notes that are
# already annotated replaces it rather than appending a second copy: a re-run
# after a later step failed starts from notes this script wrote. Anything above
# or below the fences — the changelog in particular — is passed through
# untouched.
#
# The section goes first, not last: the first release's body is every commit in
# the repo's history, and install instructions below a hundred bullets are
# instructions nobody reads.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck disable=SC1091
source "$root/scripts/lib/release.sh"

start='<!-- gooddive-install:start -->'
end='<!-- gooddive-install:end -->'

usage() {
    cat <<'USAGE'
usage: scripts/release-notes.sh --version X.Y.Z < body.md > notes.md

Reads a draft release's body on stdin and writes it back with the install
section fenced at the top. Re-running over its own output replaces the section.
USAGE
}

version=

while [ $# -gt 0 ]; do
    case "$1" in
        --version)
            version=${2:-}
            shift 2
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        *)
            printf 'release-notes: unknown argument: %s\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

# The version names the asset, and the asset name is what a reader has to match
# against the download list. An unset or half-typed version would produce notes
# pointing at a file that does not exist, so refuse rather than guess.
require_version "$version"
asset=$(asset_name_for "$version")

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
body="$work/body.md"
notes="$work/notes.md"
cat >"$body"

section=$(cat <<'SECTION'
<!-- gooddive-install:start -->
## Install

**Requires macOS 15 or later.**

1. Download **`@ASSET@`**, open it, and drag `GoodDive.app` into `/Applications`.
2. **The first launch needs one Gatekeeper exception.** In `/Applications`, right-click (or
   Control-click) `GoodDive.app` and choose **Open**, then **Open** again in the dialog macOS
   shows. It opens normally from then on.

   If macOS does not offer **Open**, clear the quarantine flag on the download instead:

   ```sh
   xattr -dr com.apple.quarantine /Applications/GoodDive.app
   ```

This build is **ad-hoc signed and not notarised**. The app is sandboxed, carries the Bluetooth
entitlement it needs, and its signature is hardened — but no Apple certificate signs it, which is
why Gatekeeper stops the first launch. The exception above is a decision you make once, not a
warning to click past; notarisation is tracked separately and will drop this step.
<!-- gooddive-install:end -->
SECTION
)
section=${section//@ASSET@/$asset}

# Rewrite over a copy rather than in place: a release body is quoted in a shell
# somewhere, and a half-consumed body must never reach `gh release edit`.
awk -v start="$start" -v end="$end" '
    inside {
        if (index($0, end)) inside = 0
        next
    }
    index($0, start) { inside = 1; next }
    # The section is followed by one blank line; dropping leading blanks keeps
    # the output stable when this runs over its own result.
    !seen && $0 ~ /^[[:space:]]*$/ { next }
    { seen = 1; print }
    END { if (inside) exit 3 }
' "$body" >"$work/stripped.md" || {
    status=$?
    if [ "$status" -eq 3 ]; then
        printf 'release-notes: %s has no closing %s; refusing to discard the notes after it\n' \
            "the body" "$end" >&2
    fi
    exit "$status"
}

{
    printf '%s\n\n' "$section"
    cat "$work/stripped.md"
} >"$notes"

cat "$notes"
