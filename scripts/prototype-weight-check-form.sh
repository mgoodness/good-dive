#!/usr/bin/env bash
# PROTOTYPE launcher — throwaway. Builds and launches the macOS app with the
# weight-check entry prototype swapped into the Equipment & weights screen.
# Cycle variants with the floating bottom bar or ← / → keys.
set -euo pipefail
cd "$(dirname "$0")/.."

DERIVED=.build/prototype-weight-check
xcodebuild -project App/GoodDive.xcodeproj -scheme GoodDive -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath "$DERIVED" \
    CODE_SIGNING_ALLOWED=NO build >/dev/null

APP="$DERIVED/Build/Products/Debug/GoodDive.app"
GOODDIVE_PROTOTYPE_WEIGHT_CHECK=1 "$APP/Contents/MacOS/GoodDive" &
echo "Launched GoodDive prototype: open Equipment & weights; variants A/B/C in the bottom bar."
wait
