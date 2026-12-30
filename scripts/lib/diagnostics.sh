# shellcheck shell=bash
# Shared evidence rules for the crash diagnostics paths (#130).
#
# Sourced, not run, so it carries no shebang: `persistence-loop.sh` prints what a
# crashing run left and `collect-test-diagnostics.sh` copies it into the uploaded
# artifact; one copy of "what counts as a crash report" and "how a Swift Testing
# log names a test" keeps those two from drifting while the output format is
# still new to us.

# The roots a crash report can land in: the user one first, because that is
# where ReportCrash writes a test helper's report.
gooddive_report_roots() {
    printf '%s\n' "${HOME}/Library/Logs/DiagnosticReports" "/Library/Logs/DiagnosticReports"
}

# Print crash report paths written in the last <minutes>. `.ips` is the macOS
# 12+ format, `.crash` the older one, and a hung helper leaves `.spin`/`.hang`
# instead.
gooddive_crash_reports() {
    local minutes="$1" root
    while IFS= read -r root; do
        [[ -d "$root" ]] || continue
        find "$root" -maxdepth 2 -type f -mmin "-${minutes}" \
            \( -name '*.ips' -o -name '*.crash' -o -name '*.spin' -o -name '*.hang' \) \
            2>/dev/null
    done < <(gooddive_report_roots)
}

# Print the last <count> tests a Swift Testing log had started. A helper killed
# by a signal prints no summary line, so these are the candidates for the test
# that was running when it died.
gooddive_started_tests() {
    local log="$1" count="${2:-5}"
    grep -a -E '◇ Test ".*" started' "$log" 2>/dev/null | tail -"${count}" || true
}
