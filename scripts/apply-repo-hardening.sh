#!/usr/bin/env bash
#
# Apply the repository settings that make main's required `swift test` check
# bite: the protect-main ruleset, squash-only merges, branch deletion on merge,
# auto-merge, Dependabot security updates, immutable releases, and required SHA
# pinning for Actions.
#
#   scripts/apply-repo-hardening.sh --dry-run   # print the calls, change nothing
#   scripts/apply-repo-hardening.sh
#
# The script prints the API value before and after for every setting it touches;
# that table is what the ticket's closing comment quotes. It is idempotent: the
# ruleset is matched by name and updated in place, and everything else is a
# PATCH/PUT of the same value.
#
# It runs `gh-personal` when present, because this is the personal repo and
# plain `gh` is the EMU account on MLB machines (docs/agents/issue-tracker.md).
# Applying needs repo-admin, so a token without it fails here, not silently.
set -euo pipefail

gh_cmd=gh
if command -v gh-personal >/dev/null 2>&1; then
    gh_cmd=gh-personal
fi

dry_run=false
if [ "${1:-}" = "--dry-run" ]; then
    dry_run=true
fi

repo=$("$gh_cmd" repo view --json nameWithOwner --jq .nameWithOwner)
ruleset_file="$(cd "$(dirname "$0")/.." && pwd)/.github/rulesets/protect-main.json"

api() { # api <gh api arguments...>
    if $dry_run; then
        # stderr, so a caller's `>/dev/null` cannot hide the plan in a dry run.
        printf 'would run: %s api %s\n' "$gh_cmd" "$*" >&2
    else
        "$gh_cmd" api "$@"
    fi
}

# One flat object of every setting this script owns, so before/after is a diff
# of two snapshots rather than a claim.
snapshot() {
    local repo_json actions_json workflow_json rulesets_json immutable_json
    repo_json=$("$gh_cmd" api "repos/${repo}")
    actions_json=$("$gh_cmd" api "repos/${repo}/actions/permissions")
    workflow_json=$("$gh_cmd" api "repos/${repo}/actions/permissions/workflow")
    rulesets_json=$("$gh_cmd" api "repos/${repo}/rulesets")
    immutable_json=$("$gh_cmd" api "repos/${repo}/immutable-releases" || echo '{"enabled":false}')
    jq -n \
        --argjson repo "$repo_json" \
        --argjson actions "$actions_json" \
        --argjson workflow "$workflow_json" \
        --argjson rulesets "$rulesets_json" \
        --argjson immutable "$immutable_json" '
        {
          allow_merge_commit: $repo.allow_merge_commit,
          allow_squash_merge: $repo.allow_squash_merge,
          allow_rebase_merge: $repo.allow_rebase_merge,
          allow_auto_merge: $repo.allow_auto_merge,
          delete_branch_on_merge: $repo.delete_branch_on_merge,
          squash_merge_commit_title: $repo.squash_merge_commit_title,
          squash_merge_commit_message: $repo.squash_merge_commit_message,
          immutable_releases: $immutable.enabled,
          dependabot_security_updates: $repo.security_and_analysis.dependabot_security_updates.status,
          secret_scanning: $repo.security_and_analysis.secret_scanning.status,
          secret_scanning_push_protection: $repo.security_and_analysis.secret_scanning_push_protection.status,
          default_workflow_permissions: $workflow.default_workflow_permissions,
          can_approve_pull_request_reviews: $workflow.can_approve_pull_request_reviews,
          sha_pinning_required: $actions.sha_pinning_required,
          rulesets: ($rulesets | map(.name) | sort)
        }'
}

before=$(snapshot)

# 1. Ruleset first: the merge settings and the auto-merge workflow below are only
#    safe once a required check can block a merge.
ruleset_name=$(jq -r .name "$ruleset_file")
existing_id=$("$gh_cmd" api "repos/${repo}/rulesets" \
    --jq ".[] | select(.name == \"${ruleset_name}\") | .id")
if [ -n "$existing_id" ]; then
    api -X PUT "repos/${repo}/rulesets/${existing_id}" --input "$ruleset_file" >/dev/null
else
    api -X POST "repos/${repo}/rulesets" --input "$ruleset_file" >/dev/null
fi

# 2. Merge settings: squash is the one method, matching the ruleset's
#    required_linear_history and allowed_merge_methods. The PR title becomes the
#    commit subject, which is why PR titles are Conventional Commits.
api -X PATCH "repos/${repo}" \
    -F allow_merge_commit=false \
    -F allow_squash_merge=true \
    -F allow_rebase_merge=false \
    -F allow_auto_merge=true \
    -F delete_branch_on_merge=true \
    -f squash_merge_commit_title=PR_TITLE \
    -f squash_merge_commit_message=COMMIT_MESSAGES >/dev/null

# 3. Security: Dependabot security updates were the one repo-level setting left
#    off while secret scanning was already on. Vulnerability alerts are its
#    prerequisite.
api -X PUT "repos/${repo}/vulnerability-alerts" >/dev/null
api -X PUT "repos/${repo}/automated-security-fixes" >/dev/null

# 4. Immutable releases: once a release is published its tag and assets lock.
#    Anything that attaches assets later must publish as late as possible
#    (release-please's draft mode) -- see docs/agents/repo-hardening.md.
api -X PUT "repos/${repo}/immutable-releases" >/dev/null

# 5. Every action is pinned to a commit SHA already, so make that a rule rather
#    than a habit. Read-modify-write: a bare PUT would reset `enabled` and
#    `allowed_actions`.
if $dry_run; then
    echo "would run: ${gh_cmd} api repos/${repo}/actions/permissions --jq '{enabled, allowed_actions, sha_pinning_required: true}' | ${gh_cmd} api -X PUT repos/${repo}/actions/permissions --input -"
else
    "$gh_cmd" api "repos/${repo}/actions/permissions" \
        --jq '{enabled, allowed_actions, sha_pinning_required: true}' |
          "$gh_cmd" api -X PUT "repos/${repo}/actions/permissions" --input - >/dev/null
fi

if $dry_run; then
    echo
    echo "before -- nothing applied under --dry-run:"
    jq . <<<"$before"
    exit 0
fi

after=$(snapshot)

jq -r -n \
    --argjson before "$before" \
    --argjson after "$after" '
    (["setting", "before", "after"] | @tsv),
    (($before | keys[]) as $key
     | [$key, ($before[$key] | tostring), ($after[$key] | tostring)]
     | @tsv)' | column -t -s $'\t'
