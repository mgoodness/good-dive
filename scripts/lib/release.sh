# shellcheck shell=bash
#
# The two facts both release scripts, and the workflow, have to agree on: what a
# version is, and what the release asset is called. One copy, because the asset
# name appears in the zip, in the workflow's upload, in the workflow's final
# check and in the install step a reader is told to download — and four copies
# of it are four chances to rename three of them.
#
# Sourced, never run:
#
#   # shellcheck disable=SC1091
#   source "$root/scripts/lib/release.sh"
#   require_version "$version"
#   asset=$(asset_name_for "$version")

# Exits 2 (the "you were told what to pass" status both scripts use) when the
# version is not a full X.Y.Z. Callers run it under `set -e`.
require_version() {
    local version=${1:-}
    if ! [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        printf 'release: --version needs a full X.Y.Z (got %s)\n' "${version:-nothing}" >&2
        return 2
    fi
}

asset_name_for() {
    printf 'GoodDive-%s.zip\n' "$1"
}
