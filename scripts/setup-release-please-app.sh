#!/usr/bin/env bash
#
# Thin pointer to the shared, cross-repo tool that wires the release-please App
# into this repository. The tool lives in dotfiles
# (dot_local/bin/executable_setup-release-please-app) and deploys to
# ~/.local/bin/setup-release-please-app, so a pointer here means the documented
# command works without carrying a copy that drifts.
#
# It installs the shared App `mgoodness-release-please` (Client ID
# Iv23lijnZgs6R7WhJM7P — public, and in ~/.config/release-please/apps.conf) on
# this repo and sets the two credentials .github/workflows/release-please.yml
# reads:
#
#   variable RELEASE_PLEASE_APP_CLIENT_ID
#   secret   RELEASE_PLEASE_APP_PRIVATE_KEY
#
# Nothing is pasted by hand: `--key-file` (and `--client-id`, if the registry
# above is missing the App) takes an op:// reference resolved through the
# 1Password CLI, so the private key never lands in this repo or in a shell
# history. The exact command, reference included, is in docs/agents/releases.md.
#
# `--dry-run` prints the `gh variable set` and `gh secret set` calls it would
# make and changes nothing; it also skips the browser step. Without it the
# script installs the App (a browser step only a human can do) and writes both
# credentials.
#
# This touches a GitHub App installation and repository secrets, so it is a
# human's one-time step, never something CI runs.
set -euo pipefail

if ! command -v setup-release-please-app >/dev/null 2>&1; then
    cat >&2 <<'EOF'
setup-release-please-app is not on PATH.
It ships with dotfiles (dot_local/bin/executable_setup-release-please-app)
and deploys to ~/.local/bin. Install dotfiles, then re-run this script.
EOF
    exit 1
fi

# The shared tool shells out to plain `gh`. Two things go wrong with that here
# (docs/agents/issue-tracker.md): plain `gh` is the EMU account on an MLB
# machine, which cannot see this personal repo, and its `gh auth status` guard
# exits non-zero while an unreachable GHES host is in its config. So give the
# tool the personal account's token and a config directory of its own: both the
# account and the host it checks are then the ones this repo needs.
config_dir=
if command -v gh-personal >/dev/null 2>&1; then
    GH_TOKEN=$(gh-personal auth token)
    config_dir=$(mktemp -d)
    GH_CONFIG_DIR=$config_dir
    export GH_TOKEN GH_CONFIG_DIR
    # Ctrl-C during the browser step should not leave the directory behind.
    trap 'rm -rf "$config_dir"' EXIT
fi

# A dry run that opens a browser and waits for Enter is not a dry run.
dry_run=false
for arg in "$@"; do
    case "$arg" in
    -n | --dry-run) dry_run=true ;;
    esac
done
if [ "$dry_run" = true ]; then
    set -- --no-install "$@"
fi

setup-release-please-app --app mgoodness-release-please "$@"
