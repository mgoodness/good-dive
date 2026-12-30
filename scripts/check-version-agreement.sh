#!/usr/bin/env bash
#
# Assert everything a release sets agrees, so a build cannot ship with a version
# number that disagrees with its tag.
#
# Two kinds of check. Structural ones run on every PR, because they catch a
# break the moment it lands rather than a release later:
#
#   - the `simple` strategy's version.txt exists and holds a version —
#     release-please updates that file but will not create it;
#   - every MARKETING_VERSION line in the files release-please rewrites still
#     carries the `// x-release-please-version` marker its generic updater
#     matches. Xcode regenerates project.pbxproj when the project is saved and
#     can drop that marker, after which the bump stops with nothing to show.
#
# The equality checks run once something has been released: version.txt and
# MARKETING_VERSION must equal the version in .release-please-manifest.json,
# which is the version the tag carries. `0.0.0` there is release-please's "no
# previous release" sentinel, not a version anything can be compared against.
#
# The release flow, the marker and the files it moves are described in
# docs/agents/releases.md.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
manifest=$root/.release-please-manifest.json
config=$root/release-please-config.json
version_file=$root/version.txt

fail() {
    printf 'check-version-agreement: %s\n' "$1" >&2
    exit 1
}

# A trailing `|| fail` on every read, so a missing or malformed input reports
# what is wrong instead of dying in the pipeline under `set -o pipefail`.
released=$(python3 - "$manifest" <<'PY'
import json
import sys

with open(sys.argv[1]) as f:
    print(json.load(f)["."])
PY
) || fail "cannot read the released version from $manifest"
[ -n "$released" ] || fail "the released version in $manifest is empty"

extra_files=$(python3 - "$config" <<'PY'
import json
import sys

with open(sys.argv[1]) as f:
    config = json.load(f)
for package in config["packages"].values():
    for extra in package.get("extra-files", []):
        if extra.get("type") == "generic":
            print(extra["path"])
PY
) || fail "cannot read the generic extra-files from $config"
[ -n "$extra_files" ] ||
    fail "$config declares no generic extra-file, so no release would bump MARKETING_VERSION"

[ -f "$version_file" ] ||
    fail "version.txt is missing; the simple release type updates it but cannot create it"

marketing_versions=
while IFS= read -r path; do
    [ -f "$root/$path" ] || fail "$path (a generic extra-file in $config) does not exist"
    on_lines=$(grep -E '^[[:space:]]*MARKETING_VERSION[[:space:]]*=' "$root/$path" || true)
    unmarked=$(printf '%s\n' "$on_lines" | grep -v 'x-release-please-version' || true)
    [ -z "$unmarked" ] ||
        fail "$path has a MARKETING_VERSION line without the // x-release-please-version marker:
$unmarked
  Restore the marker (docs/agents/releases.md) or the next release stops bumping it."
    bumped=$(printf '%s\n' "$on_lines" | sed -E 's/.*=[[:space:]]*([^;]+);.*/\1/')
    marketing_versions="$marketing_versions$bumped
"
done <<<"$extra_files"

marketing_versions=$(printf '%s\n' "$marketing_versions" | sed '/^$/d' | sort -u)
[ -n "$marketing_versions" ] ||
    fail "no MARKETING_VERSION in the files $config rewrites"

marketing_count=$(printf '%s\n' "$marketing_versions" | wc -l | tr -d ' ')
if [ "$marketing_count" -ne 1 ]; then
    fail "the build configurations disagree on MARKETING_VERSION: $(printf '%s\n' "$marketing_versions" | tr '\n' ' ')"
fi

from_version_file=$(grep -oE '[0-9]+\.[0-9]+\.[0-9]+' "$version_file" | head -1 || true)
[ -n "$from_version_file" ] || fail "no version in version.txt (expected e.g. $released)"

if [ "$released" = "0.0.0" ]; then
    echo "no release yet (.release-please-manifest.json is 0.0.0); the version files exist and are still marked, nothing to compare"
    exit 0
fi

if [ "$from_version_file" != "$released" ]; then
    fail "version.txt is $from_version_file but the last release is v$released"
fi

if [ "$marketing_versions" != "$released" ]; then
    fail "MARKETING_VERSION is $marketing_versions but the last release is v$released"
fi

echo "version.txt and MARKETING_VERSION $marketing_versions match the last release v$released"
