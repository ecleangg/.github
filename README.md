# ecleangg/.github

Shared GitHub configuration for the ecleangg org: reusable CI workflows, composite actions, workflow templates for new repos, the Renovate preset, org rulesets, repo settings, and local git hooks. This repository is public so private repos on the Free plan can call the workflows. Workflows that hold deploy credentials live in the private `ecleangg/.github-private`.

Private repos run on the self-hosted Linux pool by default; public repos run on GitHub-hosted runners (`ubuntu-slim` for light jobs). See [docs/ci-standard.md](docs/ci-standard.md) for architecture, policies, and full input tables.

## Reusable workflows

| Workflow | Purpose |
| --- | --- |
| [`bun-ci.yml`](docs/ci-standard.md#bun-ci) | Format, lint, typecheck, tests, audit, coverage, and build for Bun/TypeScript repos |
| [`rust-ci.yml`](docs/ci-standard.md#rust-ci) | Format, clippy, tests, coverage, and audit on affected workspace members |
| [`go-ci.yml`](docs/ci-standard.md#go-ci) | `gofmt`, `go vet`, tests, and vulnerability audit on affected packages |
| [`verify.yml`](docs/ci-standard.md#verify) | Single `verify` command for infra, config, and docs repos |
| [`docker-build.yml`](docs/ci-standard.md#docker-build) | Build an image without pushing, scan it, and optionally smoke-test it |
| [`image-publish.yml`](docs/ci-standard.md#image-publish) | Build once, push by digest, scan and smoke-test the digest, then tag, sign, and verify |
| [`pr-gate.yml`](docs/ci-standard.md#pr-gate) | Draft and changed-files gate for repos with multiple CI jobs |
| [`security.yml`](docs/ci-standard.md#security) | Secret scan, workflow lint, OSV, Opengrep, and Trivy configuration scan |
| [`trivy-image-scheduled.yml`](docs/ci-standard.md#trivy-image-scheduled) | Scheduled vulnerability scan of a published image |
| [`pr-hygiene.yml`](docs/ci-standard.md#pr-hygiene) | Conventional Commits title check (drives release bumps; product files require `fix`/`feat`) and labels |
| [`version.yml`](docs/ci-standard.md#version) | PR-driven versioning: draft preview on PRs, tag and published release on merge ([details](docs/ci-standard.md#versioning-and-pinning)) |
| [`repo-health.yml`](docs/ci-standard.md#repo-health) | Weekly housekeeping: standard files, stale items, old run logs, artifacts, and caches |
| [`package-prune.yml`](docs/ci-standard.md#package-prune) | Daily and post-publish pruning of container and npm versions (keeps latest and anything pinned) |

## Composite actions

| Action | Purpose |
| --- | --- |
| [`changed-files`](docs/ci-standard.md#actionschanged-files) | Changed-file list, full-run decision, `ci-scope`, `ci-rust-packages`, `ci-go-packages` |
| [`local-cache`](docs/ci-standard.md#actionslocal-cache) | Disk cache on self-hosted runners (`restore`, `save`) |
| [`postgres`](docs/ci-standard.md#actionspostgres) | Throwaway Postgres container for tests |
| [`coverage-summary`](docs/ci-standard.md#actionscoverage-summary) | Coverage report in the job summary and a sticky PR comment |
| [`sbom`](docs/ci-standard.md#actionssbom) | CycloneDX SBOM as an artifact or release asset |
| [`trivy-image`](docs/ci-standard.md#actionstrivy-image) | Image or tarball vulnerability and secret scan |

## Repository layout

| Path | Contents |
| --- | --- |
| [`workflow-templates/`](workflow-templates) | Starter workflows for new org repos (Bun, Rust, Go, verify, security, PR hygiene, repo health) |
| [`docs/local-first.md`](docs/local-first.md) | Local git hooks and draft PR policy |
| [`rulesets/`](rulesets) | Org rulesets, applied with `scripts/apply-rulesets.sh` |
| [`scripts/`](scripts) | Hook installer, commit signing setup, ruleset, environment, and repo sync scripts |
| `renovate.json`, `default.json` | Org Renovate preset (`github>ecleangg/.github`) |
| `settings.yml` | Repo settings |
