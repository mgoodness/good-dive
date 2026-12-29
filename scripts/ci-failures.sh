#!/usr/bin/env bash
# Print only the failing lines of a CI run, with the job prefix stripped.
#
#   scripts/ci-failures.sh 52524241825      # a run id
#   scripts/ci-failures.sh                  # the latest run on this branch
#
# `gh run view --log-failed` returns thousands of lines of passing output around
# the four that matter; this keeps a transcript small enough to read once.
set -uo pipefail

run="${1:-$(gh-personal run list --limit 1 --json databaseId --jq '.[0].databaseId')}"
[ -n "$run" ] || {
                   echo "no run found" >&2; exit 2
}

log=$(mktemp)
trap 'rm -f "$log"' EXIT

gh-personal run view "$run" --log-failed >"$log" 2>&1 || true

# Strip "job<TAB>step<TAB>timestamp " prefixes, then keep the signal: Swift
# Testing's ✘ lines and their detail lines, and Actions' own errors — minus
# the harness banner lines that ride along with every run.
awk -F'\t' '
    /✘|##\[error\]|error: / || /↳/ {
        line = (NF >= 3) ? $3 : $0
        sub(/^[^ ]* /, "", line)
        if (line ~ /↳ (Testing Library|Target Platform)/) next
        if (seen[line]++) next
        print line
    }
' "$log"

if ! grep -qE '✘|##\[error\]|error: ' "$log"; then
    echo "run $run has no failing lines (it may have been re-run green)" >&2
fi
