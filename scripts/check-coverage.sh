#!/usr/bin/env bash
# Run a package's test suite once with code coverage and enforce its line gates.
#
# Works locally and in both CI runners (Linux Swift container and macOS):
# `swift test --enable-code-coverage` writes the coverage JSON under
# `.build/**/codecov/<Package>.json`; we locate the newest one directly so the
# suite is never executed twice. Requires python3 (the Linux CI job installs
# it; no third-party Python packages are needed).
#
# Warnings-as-errors is enforced here with `-Xswiftc -warnings-as-errors`
# instead of `.treatAllWarnings(as: .error)` in the package manifests: Xcode's
# app-target build adds `-suppress-warnings` to local package dependency
# targets, which conflicts with the manifest-emitted `-warnings-as-errors`.
#
# GOODDIVE_TEST_LOG=<path> also writes the test output there. A helper that
# dies with signal 11 prints no summary and no coverage JSON, so without this
# the only record is the job log; with it the run leaves the tests it had
# started, which is what names the crash (#130).
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "usage: $0 <GoodDiveDomain|GoodDiveImport|GoodDivePersistence>" >&2
    exit 2
fi

package="$1"
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
package_path="$repo_root/Packages/$package"

echo "::group::coverage ${package}"
test_output() {
    swift test --package-path "$package_path" --enable-code-coverage \
        -Xswiftc -warnings-as-errors
}
if [[ -n "${GOODDIVE_TEST_LOG:-}" ]]; then
    mkdir -p "$(dirname "${GOODDIVE_TEST_LOG}")"
    test_output 2>&1 | tee "${GOODDIVE_TEST_LOG}"
else
    test_output
fi
coverage_json="$(python3 - "$package_path" "$package" <<'PY'
import pathlib
import sys

build = pathlib.Path(sys.argv[1]) / ".build"
name = f"{sys.argv[2]}.json"
candidates = [p for p in build.rglob(name) if p.parent.name == "codecov"]
if not candidates:
    sys.exit(0)
print(max(candidates, key=lambda p: p.stat().st_mtime))
PY
)"
if [[ -z "$coverage_json" || ! -f "$coverage_json" ]]; then
    echo "coverage: expected coverage JSON in '$package_path/.build' for $package" >&2
    exit 1
fi
echo "coverage: reading $coverage_json"
python3 "$repo_root/scripts/coverage_gate.py" \
    --package "$package" \
    --coverage-json "$coverage_json"
echo "::endgroup::"
