# Local-first checks and drafts

Two layers keep GitHub Actions usage low without weakening quality gates:

| Layer | Where | What runs | Skippable |
| --- | --- | --- | --- |
| 1. `pre-commit` | Developer machine | The repo's own fast hook, then `verify` on staged files only; failures block the commit | `ECLEAN_SKIP_VERIFY=1` skips `verify` (with a warning); `--no-verify` skips all hooks |
| 2. CI | GitHub Actions | Checks changed files on PRs and pushes; skips trees that already passed in CI | No |

There is no heavy `pre-push` hook: fast checks run in `pre-commit`, and full verification runs in CI.

## One-time developer setup

```sh
git clone https://github.com/ecleangg/.github && cd .github
chmod +x scripts/* githooks/*         # git checkout may omit execute bits
scripts/install-githooks              # machine-wide hook dispatcher
scripts/setup-commit-signing          # ed25519 signing key, gpg.format=ssh, commit.gpgsign=true
```

`setup-commit-signing` prints your public key. Upload it to GitHub as a **Signing Key** (public repos require signed commits).

## What `pre-commit` does

Once `install-githooks` is configured, every `git commit` runs two steps in order:

1. **Repo hook:** Runs the repo's own lightweight hook if present (`.githooks/pre-commit`, `.husky/pre-commit`, or `lefthook run pre-commit`), unchanged.
2. **Scoped `verify`:** Auto-detects `bun run verify`, `cargo xtask verify`, or `make verify` and runs it on staged files only. The hook exports the same contract as `actions/changed-files` (`CI_CHANGES_FULL=false`, `CI_CHANGES_FILES` pointing to staged paths, `CI_CHANGES_BASE=HEAD`) and adds `ci-scope`, `ci-rust-packages`, and `ci-go-packages` to `PATH`.
   - If a repo's `verify` doesn't support scoped runs, the hook skips it and prints a notice leaving it to CI. Use `ECLEAN_FULL_VERIFY=1 git commit ...` to force a full local run.
   - If the staged tree already passed, the hook skips re-running `verify`.
   - On failure, the hook blocks the commit and prints the failing command along with the tail of its output.

Each hook then chains to the repo's own `.git/hooks/<name>`, if one exists.

### Change-aware `verify` contract

A repo's `verify` command follows one contract locally and in CI (`verify.yml` exports the same variables):

- **`CI_CHANGES_FULL` unset or not `false`:** Run everything (same as `main`).
- **`CI_CHANGES_FULL=false`:** Pass changed files to file-level tools (formatters, linters) via `ci-scope`, and pass affected packages to package-level tools via `ci-rust-packages` or `ci-go-packages`. Gate repo-wide, slow, or networked checks (typechecks, full test suites, builds, audits, service-dependent tests) on `CI=true` and print a short note when skipping them locally.

### Skipping hooks

- `ECLEAN_SKIP_VERIFY=1 git commit ...` skips `verify` with a warning while still running the repo's own lightweight hook.
- `git commit --no-verify` bypasses all hooks.

## CI

CI never trusts local hook results; nothing a hook does lets CI skip checks. CI scopes work to changed files on PRs and pushes, and skips jobs whose exact variant already passed on the same git tree (see [Test results](ci-standard.md#test-results)). Draft PRs run only fast security checks (secret scanning and workflow linting); full CI starts when the PR is marked ready for review.
