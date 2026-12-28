#!/bin/sh
# PROTOTYPE runner — compiles and opens the Settings layout prototype.
# Usage: prototypes/settings-layout.sh [a|b|c]
set -eu
cd "$(dirname "$0")"
BIN="${TMPDIR:-/tmp}/good-dive-settings-proto"
xcrun swiftc -target "$(uname -m)-apple-macos15.0" settings-layout.swift -o "$BIN"
exec "$BIN" "$@"
