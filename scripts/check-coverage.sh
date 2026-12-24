#!/usr/bin/env bash
# Run a package's test suite with code coverage and enforce its line gates.
#
# Works locally and in both CI runners (Linux Swift container and macOS):
# `swift test --enable-code-coverage` writes the coverage JSON, and
# `--show-codecov-path` prints its location. No third-party tooling required.
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "usage: $0 <GoodDiveDomain|GoodDiveImport|GoodDivePersistence>" >&2
    exit 2
fi

package="$1"
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
package_path="$repo_root/Packages/$package"

echo "::group::coverage ${package}"
swift test --package-path "$package_path" --enable-code-coverage
coverage_json="$(swift test --package-path "$package_path" --show-codecov-path | tail -n 1)"
if [[ ! -f "$coverage_json" ]]; then
    echo "coverage: expected coverage JSON at '$coverage_json'" >&2
    exit 1
fi
echo "coverage: reading $coverage_json"
python3 "$repo_root/scripts/coverage_gate.py" \
    --package "$package" \
    --coverage-json "$coverage_json"
echo "::endgroup::"
