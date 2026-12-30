#!/usr/bin/env bash
# Run the Persistence test bundle N times through the coverage path CI uses, and
# fail on the first crash.
#
# On run 52590643506 (2026-12-29) the bundle's `swiftpm-testing-helper` exited
# with signal 11 under `-enable-code-coverage` and no test was named: the helper
# dies before it prints a summary, so the job log only shows the tests that had
# started. One occurrence in a day of runs is a rate, not a single data point,
# and a rate needs repetition in one place. This repeats the exact command CI
# runs (`scripts/check-coverage.sh`, coverage instrumentation included) and
# stops at the first non-zero exit.
#
#   scripts/persistence-loop.sh             # the default: 10 runs
#   scripts/persistence-loop.sh -n 20       # a rate over more runs
#   scripts/persistence-loop.sh -n 3 -o /tmp/loop-logs
#
# Default N is 10. One run is a warm coverage build plus the 95-test suite, a few
# seconds on an M-series Mac, so the default loop takes about a minute locally; a
# 20-run dispatch on a macOS runner measured 1 m 41 s and 2 m 06 s including
# checkout and the first build.
#
# Every run's output is kept under the log directory (default: a new directory
# under $TMPDIR), because the kept output is what names the crashing test. Exits
# with the first failing run's status; 0 means every run passed.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${repo_root}/scripts/lib/diagnostics.sh"
runs=10
log_dir=""

usage() {
    # The whole header comment, from line 2 down to the first `set` line: a
    # fixed range silently drops the last paragraphs as the header grows.
    awk 'NR > 1 && /^set / { exit } NR > 1' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
    case "$1" in
    -n | --runs)
        runs="${2:?--runs needs a count}"
        shift 2
        ;;
    -o | --log-dir)
        log_dir="${2:?--log-dir needs a path}"
        shift 2
        ;;
    -h | --help)
        usage
        exit 0
        ;;
    *)
        echo "unknown argument: $1" >&2
        usage >&2
        exit 2
        ;;
    esac
done

if ! [[ "$runs" =~ ^[1-9][0-9]*$ ]]; then
    echo "runs must be a positive integer, got '$runs'" >&2
    exit 2
fi

if [[ -z "$log_dir" ]]; then
    log_dir="${TMPDIR:-/tmp}/gooddive-persistence-loop-$(date -u +%Y%m%dT%H%M%SZ)"
fi
mkdir -p "$log_dir"
echo "persistence loop: ${runs} runs, logs in ${log_dir}"

report_failure() {
    local run="$1" status="$2" log="$3" attempt reports=""
    echo "::error::persistence loop run ${run}/${runs} failed with status ${status}; stopped at the first failure"
    echo "tests that had started in that run (last five first):"
    gooddive_started_tests "$log" 5
    # ReportCrash writes the report a few seconds after the process dies, so a
    # report from this run may not exist yet when the failure is printed. Poll
    # briefly for one written in the last minutes rather than listing an older
    # failure's report; the artifact step waits longer than this.
    for attempt in 1 2 3; do
        reports="$(gooddive_crash_reports 3 | sort)"
        if [[ -n "$reports" ]]; then
            break
        fi
        if ((attempt < 3)); then
            sleep 5
        fi
    done
    if [[ -n "$reports" ]]; then
        echo "diagnostic report(s) from this run:"
        printf '%s\n' "$reports"
    else
        echo "no diagnostic report appeared within 10 s; the failure artifact step waits longer"
    fi
}

for ((run = 1; run <= runs; run++)); do
    log="${log_dir}/run-${run}.log"
    echo "::group::persistence loop run ${run}/${runs}"
    start=$SECONDS
    # `if` rather than `&&` so `set -e` does not end the script before the
    # failure is described.
    status=0
    GOODDIVE_TEST_LOG="$log" bash "$repo_root/scripts/check-coverage.sh" GoodDivePersistence || status=$?
    if ((status != 0)); then
        report_failure "$run" "$status" "$log"
        exit "$status"
    fi
    echo "run ${run}/${runs} passed in $((SECONDS - start))s"
    echo "::endgroup::"
done

echo "persistence loop: ${runs}/${runs} runs passed, 0 crashes"
