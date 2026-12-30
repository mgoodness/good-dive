#!/usr/bin/env bash
# Wait for a pull request's or branch's CI run to finish, then print one line
# per job.
#
#   scripts/watch-ci.sh 110          # a PR number
#   scripts/watch-ci.sh main         # a branch
#
# Exits 0 when no job failed, 1 when any did, 2 on timeout. A skipped job (a
# workflow whose `if:` did not apply to this PR) and a neutral one are not
# failures. Polling is what an agent should not be doing by hand: this collapses
# a 30-call loop into one call that returns when there is something to say.
set -uo pipefail

target="${1:?usage: watch-ci.sh <pr-number|branch> [timeout-seconds]}"
timeout="${2:-1800}"
interval=20
deadline=$((SECONDS + timeout))

pr_json() { gh-personal pr view "$target" --json statusCheckRollup 2>/dev/null; }

# The argument's shape decides the mode; the rollup does not. A PR has no checks
# for the first seconds after it opens, and reading that emptiness as "this is a
# branch" left the loop polling a branch named after a PR number until the
# deadline — the normal case, right after opening the PR.
if [[ "$target" =~ ^[0-9]+$ ]]; then
    scope="pr"
else
    scope="branch"
fi

while ((SECONDS < deadline)); do
    if [ "$scope" = pr ]; then
        rollup=$(pr_json)
        # A rollup that has not appeared yet is "not started", never "nothing
        # failed": exiting 0 on it would report a pass this script never saw.
        total=$(jq '[(.statusCheckRollup // [])[]] | length' <<<"$rollup" 2>/dev/null)
        pending=$(jq '[(.statusCheckRollup // [])[] | select(.status != "COMPLETED")] | length' <<<"$rollup" 2>/dev/null)
        if [ "${total:-0}" -gt 0 ] && [ "${pending:-1}" = 0 ]; then
            jq -r '.statusCheckRollup[] | "\(.name)\t\(.conclusion // "-")"' <<<"$rollup"
            jq -e '[.statusCheckRollup[] | select(.conclusion != "SUCCESS" and .conclusion != "SKIPPED" and .conclusion != "NEUTRAL")] | length == 0' <<<"$rollup" >/dev/null && exit 0 || exit 1
        fi
    else
        run=$(gh-personal run list --branch "$target" --limit 1 --json databaseId,status --jq '.[0]')
        if [ -z "$run" ]; then
            echo "no run yet on $target" >&2
        elif [ "$(jq -r .status <<<"$run")" = completed ]; then
            id=$(jq -r .databaseId <<<"$run")
            gh-personal api "repos/{owner}/{repo}/actions/runs/$id/jobs" \
                --jq '.jobs[] | "\(.name)\t\(.conclusion // "-")"'
            conclusion=$(gh-personal api "repos/{owner}/{repo}/actions/runs/$id" --jq '.conclusion')
            if [ "$conclusion" = success ]; then exit 0; else exit 1; fi
        fi
    fi
    sleep "$interval"
done

echo "timed out after ${timeout}s waiting on $target" >&2
exit 2
