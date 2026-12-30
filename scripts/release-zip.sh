#!/usr/bin/env bash
#
# Archive the macOS app, ad-hoc sign it with the entitlements it ships with and
# the hardened runtime, verify what was actually built, and zip it for the
# draft release (#148).
#
# Do not zip what ci.yml builds. That job passes CODE_SIGNING_ALLOWED=NO, which
# strips the entitlements, and an unsandboxed GoodDive reads the stale
# non-sandboxed store instead of the real container — a silent empty logbook
# (docs/agents/live-store.md). Here the archive is unsigned and signing is done
# explicitly afterwards, so the shipped binary is sandboxed, hardened and
# ad-hoc signed, and #146 can notarise it later with no entitlement change.
#
#   scripts/release-zip.sh --version 0.1.0 --out-dir "$RUNNER_TEMP/release"
#
# Writes $out-dir/GoodDive-<version>.zip and $out-dir/release-report.md; the
# report is the evidence the workflow publishes to the run summary, and it
# repeats to stdout so it is readable in the job log too.
#
# Every check that can be mechanical is an assertion here rather than a line a
# human is trusted to read: hardened runtime, the ad-hoc identity (never a claim
# of a certificate), the entitlement set, and the version matching the tag. The
# one exception is `spctl`, which says what this particular machine's Gatekeeper
# policy says — see record_spctl.
set -euo pipefail

usage() {
    cat <<'USAGE'
usage: scripts/release-zip.sh --version X.Y.Z --out-dir DIR [options]

  --version X.Y.Z   The version being released; must equal version.txt and the
                    archive's CFBundleShortVersionString.
  --out-dir DIR     Where GoodDive-X.Y.Z.zip and release-report.md are written.
  --archive PATH    Where the .xcarchive goes (default: a temporary directory).
  --project PATH    The Xcode project (default: App/GoodDive.xcodeproj).
  --scheme NAME     The scheme to archive (default: GoodDive).
  --entitlements P  The entitlements to sign with
                    (default: App/GoodDive/GoodDive.entitlements).
USAGE
}

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

version=
out_dir=
archive=
project=$root/App/GoodDive.xcodeproj
scheme=GoodDive
entitlements=$root/App/GoodDive/GoodDive.entitlements

while [ $# -gt 0 ]; do
    case "$1" in
        --version) version=${2:-} && shift 2 ;;
        --out-dir) out_dir=${2:-} && shift 2 ;;
        --archive) archive=${2:-} && shift 2 ;;
        --project) project=${2:-} && shift 2 ;;
        --scheme) scheme=${2:-} && shift 2 ;;
        --entitlements) entitlements=${2:-} && shift 2 ;;
        -h | --help) usage && exit 0 ;;
        *)
            printf 'release-zip: unknown argument: %s\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if ! [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'release-zip: --version needs a full X.Y.Z (got %s)\n' "${version:-nothing}" >&2
    exit 2
fi
[ -n "$out_dir" ] || {
    printf 'release-zip: --out-dir is required\n' >&2
    exit 2
}

mkdir -p "$out_dir"
out_dir=$(cd "$out_dir" && pwd)
report=$out_dir/release-report.md
asset_name="GoodDive-${version}.zip"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# The report is written as the work happens, not at the end: a run that fails in
# the middle is the run whose evidence matters, and the trap below still
# publishes it.
: >"$report"
flushed=
flush_report() {
    [ -n "$flushed" ] && return 0
    flushed=1
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        cat "$report" >>"$GITHUB_STEP_SUMMARY"
    fi
}
trap 'flush_report' EXIT

report_line() {
    printf '%s\n' "$*" | tee -a "$report"
}

row() { # row <check> <verdict> <detail>
    report_line "| $1 | $2 | $3 |"
}

die() {
    row "**run**" "❌ failed" "$1"
    printf '\nrelease-zip: %s\n' "$1" >&2
    exit 1
}

report_line "## macOS build for v${version}"
report_line
report_line "| Check | Verdict | Detail |"
report_line "| --- | --- | --- |"

# --- the version being shipped is the version the tag names ------------------

tagged=$(grep -oE '[0-9]+\.[0-9]+\.[0-9]+' "$root/version.txt" | head -1 || true)
[ "$tagged" = "$version" ] ||
    die "version.txt says ${tagged:-nothing}, this run is releasing v$version; the archive and the release would disagree"
row "version.txt" "✅" "\`$version\`"

[ -f "$entitlements" ] ||
    die "$entitlements is missing; signing without it would ship an unsandboxed app that reads the stale store"
row "entitlements source" "✅" "\`${entitlements#"$root"/}\`"

# --- archive -----------------------------------------------------------------

archive=${archive:-$work/GoodDive.xcarchive}
rm -rf "$archive"

# CODE_SIGNING_ALLOWED=NO because the signing identity is chosen here, not by
# the project (which sets an ad-hoc identity for local macOS builds and no
# team); the entitlements are applied by the codesign call below.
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

app="$archive/Products/Applications/GoodDive.app"
[ -d "$app" ] || die "the archive holds no GoodDive.app at $app"
row "xcodebuild archive" "✅" "\`$archive\`"

# --- sign --------------------------------------------------------------------

# `--sign -` is ad-hoc: a real signature with a real code directory, and no
# certificate behind it. That is deliberate for #148 — it is what #146 replaces
# with a Developer ID Application identity, and nothing else about the build
# changes.
# stderr carries "replacing existing signature", which belongs in a log rather
# than in the table this script is building.
codesign --force --sign - --options runtime --entitlements "$entitlements" "$app" \
    >"$work/sign.log" 2>&1 ||
    {
        cat "$work/sign.log" >&2
        die "codesign failed; nothing was signed"
    }

codesign --verify --deep --strict --verbose=2 "$app" >"$work/verify.log" 2>&1 ||
    {
        cat "$work/verify.log" >&2
        die "codesign --verify rejected the signature it just made"
    }
row "codesign --verify --strict" "✅" "\`valid on disk\`, satisfies its Designated Requirement"

codesign -dvvv "$app" >"$work/dv.log" 2>&1 || die "codesign -dvvv could not describe the signature"

flags=$(grep -E '^CodeDirectory .*flags=' "$work/dv.log" | sed -E 's/.*(flags=[^ ]*).*/\1/' || true)
case "$flags" in
    *runtime*) : ;;
    *) die "the signature is not hardened: flags=${flags:-unreadable}; --options runtime was not applied" ;;
esac

# Ad-hoc, said plainly. The identity is asserted rather than assumed because a
# signed-for-the-wrong-reason asset is worse than no asset: a Developer ID build
# that is not notarised fails on a reader's Mac exactly like this one, but looks
# verified here.
if ! grep -qE '^Signature=adhoc$' "$work/dv.log"; then
    die "the signature is not ad-hoc: $(grep -E '^(Signature|Authority)=' "$work/dv.log" | tr '\n' ' '); #148 ships an ad-hoc build"
fi
if grep -qE '^Authority=' "$work/dv.log"; then
    die "the signature carries an Apple authority ($(grep -E '^Authority=' "$work/dv.log")); #148 ships an ad-hoc build"
fi
row "hardened runtime" "✅" "\`$flags\`"
row "signature identity" "⚠️ **ad-hoc**" "no Apple certificate and no notarisation ticket — Gatekeeper refuses the first launch, and the release notes say so"

# --- entitlements ------------------------------------------------------------

# `:-` rather than `-`: that form prints the entitlements as an XML plist, which
# plutil and PlistBuddy can read; the newer default is a human-facing dump.
if ! codesign -d --entitlements :- "$app" 2>/dev/null | plutil -convert xml1 -o "$work/entitlements.plist" -; then
    die "the signed app carries no readable entitlements; the sandbox would be missing"
fi

for required in com.apple.security.app-sandbox com.apple.security.device.bluetooth; do
    /usr/libexec/PlistBuddy -c "Print :$required" "$work/entitlements.plist" >/dev/null 2>&1 ||
        die "the signature has no $required entitlement; the shipped app would not be sandboxed with Bluetooth"
done
if /usr/libexec/PlistBuddy -c "Print :com.apple.developer.icloud-services" "$work/entitlements.plist" >/dev/null 2>&1; then
    die "the signature claims com.apple.developer.icloud-services; CloudKit is deferred to v1 (#91) and needs a provisioning profile"
fi
carried=$(grep -oE '<key>[^<]+</key>' "$work/entitlements.plist" | sed -E 's#</?key>##g' | paste -sd ',' - | sed 's/,/, /g')
row "entitlements" "✅" "\`${carried}\` — no \`icloud-services\`"

# --- the version the build claims -------------------------------------------

built=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist" 2>/dev/null || true)
[ "$built" = "$version" ] ||
    die "the app's CFBundleShortVersionString is ${built:-unreadable}, this run is releasing v$version"
row "CFBundleShortVersionString" "✅" "\`$built\`"

# --- what this machine's Gatekeeper makes of it ------------------------------
#
# An unnotarised build must not look verified, and this line is where that is
# written down. `spctl` answers for the machine it runs on, not for a reader's
# Mac: where assessments are disabled (`override=security disabled`) it accepts
# anything, which says nothing about the asset. Both answers are recorded as
# what they are, and neither is allowed to read as "verified".
record_spctl() {
    local status=0
    spctl -a -vvv -t exec "$app" >"$work/spctl.log" 2>&1 || status=$?
    local verdict
    verdict=$(tr '\n' ' ' <"$work/spctl.log" | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//')

    if grep -qE '^source=(Notarized Developer ID|Apple Distribution|Apple Development|Mac Developer|Developer ID)' "$work/spctl.log"; then
        die "spctl accepted the app as $(grep -E '^source=' "$work/spctl.log" | tr -d '\n'); #148 ships an ad-hoc build, so something signed it with the wrong identity"
    fi

    if grep -q 'rejected' "$work/spctl.log"; then
        row "\`spctl -a -vvv -t exec\`" "❌ \`rejected\`" "expected: no Developer ID and no notarisation ticket. \`${verdict}\`"
    elif grep -q 'override=security disabled' "$work/spctl.log"; then
        row "\`spctl -a -vvv -t exec\`" "⚠️ not measurable here" "Gatekeeper assessments are disabled on this machine (\`override=security disabled\`), so it accepts anything. The ad-hoc identity above is what a Mac with assessments enabled judges. \`${verdict}\`"
    elif grep -q 'accepted' "$work/spctl.log"; then
        die "spctl accepted the app without naming a source; refusing to record an unverified build as accepted: $verdict"
    else
        die "cannot read spctl's verdict (exit $status): $verdict"
    fi

    # syspolicy_check asks the distribution policy directly and ignores the
    # per-machine spctl override, so it still answers on a runner where
    # assessments are off. It is evidence, not an assertion: its wording moves
    # between macOS versions, and the ad-hoc identity above is the check that
    # actually bites.
    if command -v syspolicy_check >/dev/null 2>&1; then
        syspolicy_check distribution "$app" >"$work/syspolicy.log" 2>&1 || true
        local headline
        headline=$(grep -E 'Adhoc Signed App|Notary Ticket Missing' "$work/syspolicy.log" | paste -sd ';' - | sed 's/;/; /g' || true)
        if [ -n "$headline" ]; then
            row "distribution policy" "⚠️ not distributable" "$headline"
        else
            row "distribution policy" "⚠️ unexpected" "syspolicy_check raised no ad-hoc or notary objection; #148 ships an unnotarised build, so read its output in the job log"
        fi
    fi
}
record_spctl

# --- zip, then verify the zip rather than the directory it was made from -----

zip=$out_dir/$asset_name
rm -f "$zip"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app" "$zip" ||
    die "ditto could not write $asset_name"
[ -f "$zip" ] || die "ditto reported success but $asset_name does not exist"
row "$asset_name" "✅" "$(du -h "$zip" | cut -f1 | tr -d ' ')"

# What a reader downloads is the zip, so that is what gets verified: unzip it and
# ask the same questions of the extracted bundle. A signature that survives
# signing but not archiving would ship an app that cannot launch.
unzipped=$work/unzipped
mkdir -p "$unzipped"
/usr/bin/ditto -x -k "$zip" "$unzipped" || die "$asset_name does not unzip"
shipped=$unzipped/GoodDive.app
[ -d "$shipped" ] || die "$asset_name does not contain a GoodDive.app at its root"
codesign --verify --deep --strict --verbose=2 "$shipped" >"$work/zip-verify.log" 2>&1 ||
    {
        cat "$work/zip-verify.log" >&2
        die "the GoodDive.app inside $asset_name does not verify"
    }
grep -qE '^Signature=adhoc$' <(codesign -dvvv "$shipped" 2>&1) ||
    die "the GoodDive.app inside $asset_name lost its ad-hoc signature"
codesign -d --entitlements :- "$shipped" 2>/dev/null | plutil -convert xml1 -o "$work/zip-entitlements.plist" - ||
    die "the GoodDive.app inside $asset_name carries no readable entitlements"
/usr/libexec/PlistBuddy -c 'Print :com.apple.security.app-sandbox' "$work/zip-entitlements.plist" >/dev/null 2>&1 ||
    die "the GoodDive.app inside $asset_name lost its sandbox entitlement"
shipped_version=$(plutil -extract CFBundleShortVersionString raw "$shipped/Contents/Info.plist" 2>/dev/null || true)
[ "$shipped_version" = "$version" ] ||
    die "the app inside $asset_name claims ${shipped_version:-no version}, this run is releasing v$version"
row "extracted from the zip" "✅" "signature, entitlements and version survive the archive"

report_line
report_line "**Ad-hoc signed, not notarised.** Gatekeeper will refuse the first launch until the download is opened deliberately (right-click → Open) or the quarantine flag is cleared; the release notes carry that step. Notarisation is #146."
report_line
report_line "sha256 \`$(shasum -a 256 "$zip" | cut -d' ' -f1)\` · $(du -h "$zip" | cut -f1 | tr -d ' ') · \`$(basename "$zip")\`"

flush_report
