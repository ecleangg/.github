# Org rulesets

Apply these with `scripts/apply-rulesets.sh`. Org rulesets, required reviewers, and environment protection require a paid GitHub plan; we keep the definitions here so upgrading is one command.

- `main-protection`: Default branch of every repo. Blocks deletion and force pushes, enforces linear history, requires squash-merged PRs, dismisses stale approvals, and requires resolved conversations. Org admins can bypass via PR.
- `signed-commits-public`: Requires signed commits on public repos (`.github`, `mta-sts`).
- `release-tags`: Protects `v*` tags from deletion, movement, and force pushes.

## Paid-plan checklist

When upgrading to a paid plan:

1. Run `scripts/apply-rulesets.sh`.
2. Run `scripts/protect-environments.sh <reviewers>`.
3. Enable GitHub Secret Protection and Code Security for the org (secret scanning, push protection, and code scanning on private repos).
4. Raise `required_approving_review_count` to `1` on repos with multiple contributors.
5. Add `required_status_checks` and `CODEOWNERS` where automatic review requests make sense.
