#!/usr/bin/env bash
# Gather the evidence a crashed test run leaves where the job can upload it.
#
# A macOS test step that dies with signal 11 uploads nothing by default: the
# crash reports live under `~/Library/Logs/DiagnosticReports` (or the system
# `/Library/Logs/DiagnosticReports`), outside the checkout, and the helper dies
# before it prints a summary, so the job log names no test. This copies the
# recent reports, every test output it is given, and a summary that names the
# tests each output had started (#130).
#
#   scripts/collect-test-diagnostics.sh <destination> [log-or-directory ...]
#
# Run it from a `if: failure()` step and upload <destination> as an artifact.
# It never fails the collection itself: a missing directory is a warning, not a
# reason to lose the rest of the evidence.
set -uo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${repo_root}/scripts/lib/diagnostics.sh"

dest="${1:?usage: collect-test-diagnostics.sh <destination> [log-or-directory ...]}"
shift

mkdir -p "${dest}/DiagnosticReports" "${dest}/logs"

# Only the last three hours of crash reports are copied: a fresh runner has
# nothing older, and on a developer machine the directory also holds unrelated
# failures from previous days.
#
# A wait, too: ReportCrash writes the report a few seconds after the process
# dies, which is after the failed step has already returned. A probe run of the
# induced crash (#130) collected zero reports three seconds in, so this polls
# briefly rather than trusting the first look.
collect_reports() {
    local report
    while IFS= read -r report; do
        cp "$report" "${dest}/DiagnosticReports/" 2>/dev/null
    done < <(gooddive_crash_reports 180)
}

has_report() {
    [[ -n "$(find "${dest}/DiagnosticReports" -type f -print -quit 2>/dev/null)" ]]
}

collect_reports
if ! has_report; then
    for attempt in 1 2 3 4 5 6; do
        sleep 5
        collect_reports
        has_report && break
        echo "collect-test-diagnostics: no crash report after $((attempt * 5)) s"
    done
fi

# The test output each coverage run tee'd (GOODDIVE_TEST_LOG), or a loop's log
# directory, so the summary below can name the tests that had started.
for source in "$@"; do
    if [[ -d "$source" ]]; then
        cp -R "${source}/." "${dest}/logs/" 2>/dev/null
    elif [[ -f "$source" ]]; then
        cp "$source" "${dest}/logs/" 2>/dev/null
    else
        echo "collect-test-diagnostics: no such path: ${source}" >&2
    fi
done

summary="${dest}/summary.txt"
{
    echo "run: ${GITHUB_RUN_ID:-local} attempt ${GITHUB_RUN_ATTEMPT:-1}"
    echo "job: ${GITHUB_JOB:-local}"
    echo "commit: ${GITHUB_SHA:-$(git rev-parse HEAD 2>/dev/null || echo unknown)}"
    echo "reports collected: $(find "${dest}/DiagnosticReports" -type f | wc -l | tr -d ' ')"
    echo "swift: $(swift --version 2>&1 | head -2 | tr '\n' ' ')"
    echo "xcode: $(xcodebuild -version 2>/dev/null | head -2 | tr '\n' ' ' || echo 'not installed')"
    echo "uname: $(uname -a)"
    echo
    echo "tests that had started in each retained output (last five first). A helper"
    echo "killed by a signal prints no summary, so the crashing test is among these:"
    found_any=false
    for log in "${dest}/logs"/*; do
        [[ -f "$log" ]] || continue
        grep -aq -E '◇ Test ".*" started' "$log" || continue
        found_any=true
        echo
        echo "== ${log##*/}"
        gooddive_started_tests "$log" 5
    done
    if [[ "$found_any" == false ]]; then
        echo
        echo "(no retained output lists a started test)"
    fi
} >"$summary"

echo "collect-test-diagnostics: wrote ${summary}"

# Name the tests on the run's summary page too, so the next occurrence does not
# need the artifact downloaded to say which test it was.
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    {
        echo '### Test diagnostics'
        echo '```'
        cat "$summary"
        echo '```'
    } >>"${GITHUB_STEP_SUMMARY}"
fi
