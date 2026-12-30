#!/usr/bin/env bash
#
# Produce the macOS release artifact: archive the app, ad-hoc sign it with the
# entitlements it ships with and the hardened runtime, verify what was actually
# built, and zip it for the draft release (#148).
#
# Do not zip what ci.yml builds. That job passes CODE_SIGNING_ALLOWED=NO, which
# strips the entitlements, and an unsandboxed GoodDive reads the stale
# non-sandboxed store instead of the real container — a silent empty logbook
# (docs/agents/live-store.md). Here the archive is unsigned and signing is done
# explicitly afterwards, so the shipped binary is sandboxed, hardened and
# ad-hoc signed, and #146 can notarise that same binary later with no
# entitlement change in between.
#
#   scripts/release-artifact.sh --version 0.1.0 --out-dir "$RUNNER_TEMP/release"
#
# Writes $out-dir/GoodDive-<version>.zip and $out-dir/release-report.md; the
# report is the evidence the workflow publishes to the run summary, and it
# repeats to stdout so it is readable in the job log too.
#
# Every check that can be mechanical is an assertion here rather than a line a
# human is trusted to read: hardened runtime, the ad-hoc identity (never a claim
# of a certificate), the entitlement set, and the version matching the tag — and
# the whole set is asserted twice, once on the archive and once on the bundle
# unzipped from the asset, because a signature that survives signing but not
# archiving ships an app that cannot launch. The one check that answers for the
# machine rather than the build is `spctl`; see record_spctl.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck disable=SC1091
source "$root/scripts/lib/release.sh"

project=$root/App/GoodDive.xcodeproj
scheme=GoodDive
entitlements=$root/App/GoodDive/GoodDive.entitlements

usage() {
    cat <<'USAGE'
usage: scripts/release-artifact.sh --version X.Y.Z --out-dir DIR

  --version X.Y.Z   The version being released; must equal version.txt and the
                    archive's CFBundleShortVersionString.
  --out-dir DIR     Where GoodDive-X.Y.Z.zip and release-report.md are written.
USAGE
}

version=
out_dir=

while [ $# -gt 0 ]; do
    case "$1" in
        --version)
            version=${2:-}
            shift 2
            ;;
        --out-dir)
            out_dir=${2:-}
            shift 2
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        *)
            printf 'release-artifact: unknown argument: %s\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

require_version "$version"
[ -n "$out_dir" ] || {
    printf 'release-artifact: --out-dir is required\n' >&2
    exit 2
}

mkdir -p "$out_dir"
out_dir=$(cd "$out_dir" && pwd)
report=$out_dir/release-report.md
asset=$(asset_name_for "$version")
zip=$out_dir/$asset
work=$(mktemp -d)

# One trap, because a second `trap … EXIT` replaces the first: this one bids the
# report goodbye to the run summary and removes the archive and its unzipped
# copy, and it runs on failure too — the report is written as the work happens,
# so a run that dies mid-way still publishes the evidence.
flushed=
flush_report() {
    [ -n "$flushed" ] && return 0
    flushed=1
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        cat "$report" >>"$GITHUB_STEP_SUMMARY"
    fi
}
trap 'flush_report; rm -rf "$work"' EXIT

: >"$report"

report_line() {
    printf '%s\n' "$*" | tee -a "$report"
}

row() { # row <check> <verdict> <detail>
    report_line "| $1 | $2 | $3 |"
}

die() {
    row "**run**" "❌ failed" "$1"
    printf '\nrelease-artifact: %s\n' "$1" >&2
    exit 1
}

# --- what is being released -------------------------------------------------

report_line "## macOS build for v${version}"
report_line
report_line "| Check | Verdict | Detail |"
report_line "| --- | --- | --- |"

tagged=$(grep -oE '[0-9]+\.[0-9]+\.[0-9]+' "$root/version.txt" | head -1 || true)
[ "$tagged" = "$version" ] ||
    die "version.txt says ${tagged:-nothing}, this run is releasing v$version; the archive and the release would disagree"
row "version.txt" "✅" "\`$version\`"

[ -f "$entitlements" ] ||
    die "$entitlements is missing; signing without it would ship an unsandboxed app that reads the stale store"
row "entitlements source" "✅" "\`${entitlements#"$root"/}\`"

# --- archive -----------------------------------------------------------------

archive=$work/GoodDive.xcarchive

# CODE_SIGNING_ALLOWED=NO because the signing identity is chosen below, not by
# the project (which sets an ad-hoc identity for local macOS builds and no
# team); the entitlements are applied by the codesign call.
xcodebuild archive \
    -project "$project" \
    -scheme "$scheme" \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -archivePath "$archive" \
    CODE_SIGNING_ALLOWED=NO \
    >"$work/archive.log" 2>&1 ||
    {
        tail -40 "$work/archive.log" >&2
        die "xcodebuild archive failed (last 40 lines of its log above)"
    }

app=$archive/Products/Applications/GoodDive.app
[ -d "$app" ] || die "the archive holds no GoodDive.app at $app"
row "xcodebuild archive" "✅" "\`Release\`, unsigned — signing is explicit below"

# --- sign --------------------------------------------------------------------

# `--sign -` is ad-hoc: a real signature with a real code directory, and no
# certificate behind it. That is deliberate for #148 — it is what #146 replaces
# with a Developer ID Application identity, and nothing else about the build
# changes. stderr carries "replacing existing signature", which belongs in a log
# rather than in the table this script is building.
codesign --force --sign - --options runtime --entitlements "$entitlements" "$app" \
    >"$work/sign.log" 2>&1 ||
    {
        cat "$work/sign.log" >&2
        die "codesign failed; nothing was signed"
    }

# --- verify, once per bundle -------------------------------------------------

# Each assertion writes what it proved to $work/detail.txt rather than printing
# it, so a failure inside one cannot have its message swallowed by a command
# substitution, and the table below stays readable. `die` names the bundle it was
# looking at, which is what makes a run that fails on the unzipped copy legible.
assert_signature() { # assert_signature <bundle> <label>
    local bundle=$1 label=$2 flags

    codesign --verify --deep --strict --verbose=2 "$bundle" >"$work/verify.log" 2>&1 ||
        {
            cat "$work/verify.log" >&2
            die "$label: codesign --verify rejected the signature"
        }

    codesign -dvvv "$bundle" >"$work/dv.log" 2>&1 ||
        die "$label: codesign -dvvv could not describe the signature"

    flags=$(grep -E '^CodeDirectory .*flags=' "$work/dv.log" | sed -E 's/.*(flags=[^ ]*).*/\1/' || true)
    case "$flags" in
        *runtime*) : ;;
        *) die "$label: the signature is not hardened: flags=${flags:-unreadable}; --options runtime was not applied" ;;
    esac

    # Ad-hoc, said plainly. The identity is asserted rather than assumed because
    # a signed-for-the-wrong-reason asset is worse than no asset: a Developer ID
    # build that is not notarised fails on a reader's Mac exactly like this one,
    # but looks verified here.
    if ! grep -qE '^Signature=adhoc$' "$work/dv.log"; then
        die "$label: the signature is not ad-hoc ($(grep -E '^(Signature|Authority)=' "$work/dv.log" | tr '\n' ' ')); #148 ships an ad-hoc build"
    fi
    if grep -qE '^Authority=' "$work/dv.log"; then
        die "$label: the signature carries an Apple authority ($(grep -E '^Authority=' "$work/dv.log")); #148 ships an ad-hoc build"
    fi

    printf '%s' "$flags" >"$work/detail.txt"
}

assert_entitlements() { # assert_entitlements <bundle> <label> <slug>
    local bundle=$1 label=$2 plist=$work/entitlements-$3.plist required

    # `:-` rather than `-`: that form prints the entitlements as an XML plist,
    # which plutil and PlistBuddy can read; the newer default is a human-facing
    # dump.
    codesign -d --entitlements :- "$bundle" 2>/dev/null | plutil -convert xml1 -o "$plist" - ||
        die "$label: the signed app carries no readable entitlements; the sandbox would be missing"

    for required in com.apple.security.app-sandbox com.apple.security.device.bluetooth; do
        /usr/libexec/PlistBuddy -c "Print :$required" "$plist" >/dev/null 2>&1 ||
            die "$label: the signature has no $required entitlement; the shipped app would not be sandboxed with Bluetooth"
    done
    if /usr/libexec/PlistBuddy -c 'Print :com.apple.developer.icloud-services' "$plist" >/dev/null 2>&1; then
        die "$label: the signature claims com.apple.developer.icloud-services; CloudKit is deferred to v1 (#91) and needs a provisioning profile"
    fi

    grep -oE '<key>[^<]+</key>' "$plist" | sed -E 's#</?key>##g' | paste -sd ',' - | sed 's/,/, /g' >"$work/detail.txt"
}

assert_version() { # assert_version <bundle> <label>
    local built
    built=$(plutil -extract CFBundleShortVersionString raw "$1/Contents/Info.plist" 2>/dev/null || true)
    [ "$built" = "$version" ] ||
        die "$2: the app claims ${built:-no version}, this run is releasing v$version"
    printf '%s' "$built" >"$work/detail.txt"
}

assert_signature "$app" "the archive"
row "codesign --verify --strict" "✅" "\`valid on disk\`, satisfies its Designated Requirement"
row "hardened runtime" "✅" "\`$(cat "$work/detail.txt")\`"

assert_entitlements "$app" "the archive" archive
row "entitlements" "✅" "\`$(cat "$work/detail.txt")\` — no \`icloud-services\`"

assert_version "$app" "the archive"
row "CFBundleShortVersionString" "✅" "\`$(cat "$work/detail.txt")\`"

row "signature identity" "⚠️ **ad-hoc**" "no Apple certificate and no notarisation ticket — Gatekeeper refuses the first launch, and the release notes say so"

# --- what this machine's Gatekeeper makes of it ------------------------------
#
# An unnotarised build must not look verified, and this is where that is written
# down. `spctl` answers for the machine it runs on, not for a reader's Mac:
# where assessments are disabled (`override=security disabled`) it accepts
# anything, which says nothing about the asset. That case is not allowed to pass
# on the environment's word either — it falls back to the distribution policy,
# which judges the bundle rather than the machine. A run with neither verdict
# fails, because a green run must carry a record that this build is rejected or
# not distributable, never a shrug.
record_spctl() {
    local status=0 verdict headline
    spctl -a -vvv -t exec "$app" >"$work/spctl.log" 2>&1 || status=$?
    verdict=$(tr '\n' ' ' <"$work/spctl.log" | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//')

    if grep -qE '^source=(Notarized Developer ID|Apple Distribution|Apple Development|Mac Developer|Developer ID)' "$work/spctl.log"; then
        die "spctl accepted the app as $(grep -E '^source=' "$work/spctl.log" | tr -d '\n'); #148 ships an ad-hoc build, so something signed it with the wrong identity"
    fi

    if grep -q 'rejected' "$work/spctl.log"; then
        row "\`spctl -a -vvv -t exec\`" "❌ \`rejected\`" "expected: no Developer ID and no notarisation ticket. \`$verdict\`"
        return 0
    fi

    if ! grep -q 'override=security disabled' "$work/spctl.log"; then
        die "cannot read spctl's verdict (exit $status): $verdict"
    fi

    # Assessments are off, so spctl said nothing about this build. Ask the
    # distribution policy instead, which ignores that per-machine override.
    command -v syspolicy_check >/dev/null 2>&1 ||
        die "Gatekeeper assessments are disabled on this runner (override=security disabled) and syspolicy_check is missing, so this run cannot record that the build is rejected; refusing to report an unnotarised app as verified"

    syspolicy_check distribution "$app" >"$work/syspolicy.log" 2>&1 || true
    headline=$(grep -E 'Adhoc Signed App|Notary Ticket Missing' "$work/syspolicy.log" | paste -sd ';' - | sed 's/;/; /g' || true)
    [ -n "$headline" ] ||
        die "syspolicy_check finds nothing to reject, and spctl could not assess this machine; #148 ships an unnotarised build, so read $work/syspolicy.log"

    row "\`spctl -a -vvv -t exec\`" "⚠️ not measurable here" "Gatekeeper assessments are disabled on this machine (\`override=security disabled\`), so it accepts anything. \`$verdict\`"
    row "distribution policy" "⚠️ not distributable" "\`$headline\` — this is what Gatekeeper judges on a Mac with assessments on"
}
record_spctl

# --- zip, then verify the zip rather than the directory it was made from -----

rm -f "$zip"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app" "$zip" ||
    die "ditto could not write $asset"
[ -f "$zip" ] || die "ditto reported success but $asset does not exist"

human_size() { du -h "$1" | cut -f1 | tr -d ' '; }
row "$asset" "✅" "$(human_size "$zip")"

# What a reader downloads is the zip, so that is what gets verified: unzip it and
# ask the same questions of the extracted bundle.
unzipped=$work/unzipped
mkdir -p "$unzipped"
/usr/bin/ditto -x -k "$zip" "$unzipped" || die "$asset does not unzip"
shipped=$unzipped/GoodDive.app
[ -d "$shipped" ] || die "$asset does not contain a GoodDive.app at its root"

assert_signature "$shipped" "$asset"
assert_entitlements "$shipped" "$asset" zip
assert_version "$shipped" "$asset"
row "extracted from the zip" "✅" "signature, hardened runtime, entitlements and version all survive the archive"

report_line
report_line "**Ad-hoc signed, not notarised.** Gatekeeper will refuse the first launch until the download is opened deliberately (right-click → Open) or the quarantine flag is cleared; the release notes carry that step. Notarisation is #146."
report_line
report_line "sha256 \`$(shasum -a 256 "$zip" | cut -d' ' -f1)\` · $(human_size "$zip") · \`$asset\`"
