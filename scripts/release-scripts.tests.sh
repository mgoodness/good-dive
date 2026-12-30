#!/usr/bin/env bash
#
# Tests for the two release scripts, run as `bash scripts/release-scripts.tests.sh`
# (the `release-scripts` job in ci.yml, which is part of the required check).
#
# Both seams are the scripts' whole interfaces, so nothing here looks inside
# them. `release-notes.sh` takes a draft's body on stdin and writes it back with
# the install section; `release-artifact.sh` refuses bad input before it starts a
# build. The section can be reworded without touching a test — what must not
# change is where it sits, that the version names the asset actually attached,
# that re-running annotates a draft that is already annotated instead of growing
# a second copy, and that the artifact script never starts an archive for input
# it already knows is wrong.
#
# The re-run case is the one that matters: `release-macos.yml` annotates the
# draft last, and a re-run after a later failure starts from notes it already
# wrote.
set -euo pipefail

scripts="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
notes_script=$scripts/release-notes.sh
artifact_script=$scripts/release-artifact.sh
root=$(cd "$scripts/.." && pwd)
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
    bash "$notes_script" --version 0.1.0 "$@" <"$in" >"$out"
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
bash "$notes_script" --version 0.2.0 <"$work/annotated.md" >"$work/next.md"
contains "$work/next.md" "GoodDive-0.2.0.zip"
absent "$work/next.md" "GoodDive-0.1.0.zip"
once "$work/next.md" "<!-- gooddive-install:start -->"
once "$work/next.md" "<!-- gooddive-install:end -->"

# --- handed a body it should refuse ----------------------------------------

case_ "an invalid version fails instead of naming an asset that will not exist"
printf 'notes\n' >"$work/body.md"
if bash "$notes_script" --version 0.1 <"$work/body.md" >"$work/out.md" 2>"$work/err.txt"; then
    bad "a malformed version should exit non-zero"
fi
contains "$work/err.txt" "--version"

case_ "a missing --version fails"
if bash "$notes_script" <"$work/body.md" >"$work/out.md" 2>"$work/err.txt"; then
    bad "a missing --version should exit non-zero"
fi
if [ -s "$work/out.md" ]; then
    bad "a refused run should write no notes"
fi

case_ "an unknown argument is refused, not silently ignored"
if bash "$notes_script" --tag v9.9.9 <"$work/body.md" >"$work/out.md" 2>"$work/err.txt"; then
    bad "an unknown argument should exit non-zero"
fi
if [ -s "$work/out.md" ]; then
    bad "a refused run should write no notes"
fi

case_ "--help explains the interface and annotates nothing"
if ! bash "$notes_script" --help >"$work/help.md" 2>/dev/null; then
    bad "--help should exit 0"
fi
contains "$work/help.md" "--version"
if grep -qF 'gooddive-install' "$work/help.md"; then
    bad "--help should print usage, not notes"
fi

case_ "text a maintainer wrote around the section survives a re-run"
{
    echo "Read the notes before publishing."
    cat "$work/annotated.md"
    echo "Thanks for using Good Dive."
} >"$work/curated.md"
annotate "$work/curated.md" "$work/curated-again.md"
contains "$work/curated-again.md" "Read the notes before publishing."
contains "$work/curated-again.md" "Thanks for using Good Dive."
once "$work/curated-again.md" "<!-- gooddive-install:start -->"

# --- a draft with no generated notes ---------------------------------------

case_ "an empty body still gets the install section"
: >"$work/empty.md"
annotate "$work/empty.md" "$work/from-empty.md"
contains "$work/from-empty.md" "GoodDive-0.1.0.zip"
once "$work/from-empty.md" "<!-- gooddive-install:start -->"

# --- release-artifact.sh refuses bad input before it builds anything --------
#
# These run on any machine: every case below is decided before `xcodebuild` is
# called, which is the point — a release run must not spend ten minutes archiving
# before discovering the tag and version.txt disagree.

released=$(cat "$root/version.txt")
wrong=9.9.9
[ "$wrong" = "$released" ] && wrong=9.9.8

run_artifact() { # run_artifact <out> <args...>; sets status
    local out=$1
    shift
    status=0
    bash "$artifact_script" "$@" >"$out" 2>"$out.err" || status=$?
}

case_ "a version.txt that disagrees with the tag fails before anything is archived"
run_artifact "$work/mismatch.out" --version "$wrong" --out-dir "$work/mismatch"
if [ "$status" -eq 0 ]; then bad "a version disagreeing with version.txt should exit non-zero"; fi
contains "$work/mismatch.out.err" "version.txt"
absent "$work/mismatch.out" "xcodebuild"
if [ -e "$work/mismatch/GoodDive-${wrong}.zip" ]; then
    bad "a refused run should write no asset"
fi

case_ "a refused run still writes the report, so the run summary names the failure"
contains "$work/mismatch/release-report.md" "❌ failed"
contains "$work/mismatch/release-report.md" "version.txt"

case_ "a malformed version is refused, naming the flag"
run_artifact "$work/badversion.out" --version 0.1 --out-dir "$work/badversion"
if [ "$status" -eq 0 ]; then bad "a malformed version should exit non-zero"; fi
contains "$work/badversion.out.err" "--version"

case_ "a missing --out-dir is refused"
run_artifact "$work/noout.out" --version "$released"
if [ "$status" -eq 0 ]; then bad "a missing --out-dir should exit non-zero"; fi
contains "$work/noout.out.err" "--out-dir"

case_ "an unknown argument is refused rather than silently ignored"
run_artifact "$work/unknown.out" --version "$released" --out-dir "$work/unknown" --sign-identity "Developer ID Application"
if [ "$status" -eq 0 ]; then bad "an unknown argument should exit non-zero"; fi
contains "$work/unknown.out.err" "--sign-identity"

case_ "--help explains the interface and archives nothing"
run_artifact "$work/artifact-help.out" --help
if [ "$status" -ne 0 ]; then bad "--help should exit 0"; fi
contains "$work/artifact-help.out" "--out-dir"
absent "$work/artifact-help.out" "## macOS build"

if [ "$failures" -ne 0 ]; then
    printf 'release-notes: %d assertion(s) failed\n' "$failures" >&2
    exit 1
fi
echo "release-scripts: all cases pass"
