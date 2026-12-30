#!/usr/bin/env bash
#
# Tests for scripts/release-notes.sh, run as `bash scripts/release-notes.tests.sh`.
#
# The seam is the script's whole interface: a release body on stdin, an annotated
# body on stdout. Nothing here looks inside it, so the section can be reworded
# without touching a test — what must not change is where the section sits, that
# the version names the asset actually attached, and that re-running annotates a
# draft that is already annotated instead of growing a second copy.
#
# The re-run case is the one that matters: `release-macos.yml` annotates the
# draft last, and a re-run after a later failure starts from notes it already
# wrote.
set -euo pipefail

script="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/release-notes.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

failures=0
current=

# A test is a case name and a body that runs assertions; the first failing
# assertion is reported with the case it belonged to, and every case still runs.
case_() {
    current=$1
    echo "· ${current}"
}
bad() {
    printf '  FAIL (%s): %s\n' "$current" "$1" >&2
    failures=$((failures + 1))
}

contains() {
    if ! grep -qF -- "$2" "$1"; then bad "expected: $2"; fi
}
absent() {
    if grep -qF -- "$2" "$1"; then bad "unexpected: $2"; fi
}
once() {
    local count
    count=$(grep -cF -- "$2" "$1" || true)
    if [ "$count" != 1 ]; then bad "expected exactly one '$2', found $count"; fi
}

annotate() { # annotate <in> <out> [extra args...]
    local in=$1 out=$2
    shift 2
    bash "$script" --version 0.1.0 "$@" <"$in" >"$out"
}

changelog=$(cat <<'BODY'
## [0.1.0](https://github.com/mgoodness/good-dive/releases/tag/v0.1.0) (2026-01-04)

### Features

* record a dive from the Peregrine TX
BODY
)

# --- a body that has never been annotated -----------------------------------

case_ "a generated changelog keeps its text, below the install section"
printf '%s\n' "$changelog" >"$work/changelog.md"
annotate "$work/changelog.md" "$work/annotated.md"
contains "$work/annotated.md" "* record a dive from the Peregrine TX"
contains "$work/annotated.md" "## [0.1.0](https://github.com/mgoodness/good-dive/releases/tag/v0.1.0) (2026-01-04)"
# Above, not below: a reader who needs the install step should not scroll past a
# 109-bullet changelog to find it.
first_line=$(head -1 "$work/annotated.md")
if [ "$first_line" != "<!-- gooddive-install:start -->" ]; then
    bad "the section should start the body, found: ${first_line}"
fi

case_ "the section names the asset and states the ad-hoc signature plainly"
contains "$work/annotated.md" "GoodDive-0.1.0.zip"
contains "$work/annotated.md" "ad-hoc"
absent "$work/annotated.md" "notarised by Apple"

case_ "the section carries both Gatekeeper escapes the ticket asks for"
contains "$work/annotated.md" "right-click"
contains "$work/annotated.md" "xattr -dr com.apple.quarantine /Applications/GoodDive.app"

# --- re-running over already-annotated notes --------------------------------

case_ "annotating annotated notes changes nothing"
annotate "$work/annotated.md" "$work/twice.md"
if ! diff -u "$work/annotated.md" "$work/twice.md" >"$work/twice.diff"; then
    bad "the second run differs:"
    cat "$work/twice.diff" >&2
fi

case_ "a re-run replaces a stale section instead of keeping it"
bash "$script" --version 0.2.0 <"$work/annotated.md" >"$work/next.md"
contains "$work/next.md" "GoodDive-0.2.0.zip"
absent "$work/next.md" "GoodDive-0.1.0.zip"
once "$work/next.md" "<!-- gooddive-install:start -->"
once "$work/next.md" "<!-- gooddive-install:end -->"

# --- handed a body it should refuse ----------------------------------------

case_ "an invalid version fails instead of naming an asset that will not exist"
printf 'notes\n' >"$work/body.md"
if bash "$script" --version 0.1 <"$work/body.md" >"$work/out.md" 2>"$work/err.txt"; then
    bad "a malformed version should exit non-zero"
fi
contains "$work/err.txt" "--version"

case_ "a missing --version fails"
if bash "$script" <"$work/body.md" >"$work/out.md" 2>"$work/err.txt"; then
    bad "a missing --version should exit non-zero"
fi
if [ -s "$work/out.md" ]; then
    bad "a refused run should write no notes"
fi

case_ "an unknown argument is refused, not silently ignored"
if bash "$script" --tag v9.9.9 <"$work/body.md" >"$work/out.md" 2>"$work/err.txt"; then
    bad "an unknown argument should exit non-zero"
fi
if [ -s "$work/out.md" ]; then
    bad "a refused run should write no notes"
fi

case_ "--help explains the interface and annotates nothing"
if ! bash "$script" --help >"$work/help.md" 2>/dev/null; then
    bad "--help should exit 0"
fi
contains "$work/help.md" "--version"
if [ -s "$work/out.md" ] && grep -qF 'gooddive-install' "$work/help.md"; then
    bad "--help should print usage, not notes"
fi

# --- a draft with no generated notes ---------------------------------------

case_ "an empty body still gets the install section"
: >"$work/empty.md"
annotate "$work/empty.md" "$work/from-empty.md"
contains "$work/from-empty.md" "GoodDive-0.1.0.zip"
once "$work/from-empty.md" "<!-- gooddive-install:start -->"

if [ "$failures" -ne 0 ]; then
    printf 'release-notes: %d assertion(s) failed\n' "$failures" >&2
    exit 1
fi
echo "release-notes: all cases pass"
