# CI standard

Shared CI architecture, policies, and workflow reference for ecleangg repositories. Reusable workflows and composite actions live in this public repository (`ecleangg/.github`) so private repos on the Free plan can call them. Workflows that hold deploy credentials live in the private `ecleangg/.github-private`. Nothing uploads to GitHub Code Scanning (private repos on the Free plan cannot use it); every check writes a Markdown summary table and reports status through its exit code.

## Runners

Runner placement follows repository visibility: public repositories run on GitHub-hosted runners, and private repositories run on self-hosted Linux or Windows pools. Every workflow accepts a `runs-on` input (a runner label such as `ubuntu-24.04` or a JSON array of labels). When left empty, each shared workflow selects a runner based on `github.event.repository.private`:

- **Public repo:** `ubuntu-slim` for light jobs (`pr-gate`, `pr-hygiene`, `pr-comments`, `repo-health`, `package-prune`, `trivy-image-scheduled`, and all `security` jobs), `ubuntu-24.04` for everything else.
- **Private repo (or events without repository context):** the self-hosted Linux pool.

| Pool | Labels | Use |
| --- | --- | --- |
| Linux | `["self-hosted","Linux","X64"]` (default) | General CI on ephemeral just-in-time Linux runners; deploys use a separate runner (see [Deploy runner](#deploy-runner)) |
| Linux heavy | `["self-hosted","Linux","X64","heavy"]` | Builds, tests, E2E, and container image builds (opt-in; see [Runner pools](#runner-pools)) |
| Linux light | `["self-hosted","Linux","X64","light"]` | Gates, lint, scans, hygiene, and aggregators (opt-in) |
| Windows | `["self-hosted","Windows","X64"]` | Windows-only jobs that require no secrets |
| GitHub-hosted | `ubuntu-24.04`, `ubuntu-slim` | Public repos (self-hosted pools do not serve them); this repo's self-test runs on `ubuntu-slim` |

Placement rules:

- **Public repositories:** Always use GitHub-hosted runners.
- **Private repositories:** Always use self-hosted runners, except for short scheduled jobs (seconds, once or twice a week) that need no secrets and no access to private network hosts. Jobs that mint the eclean CI app token or read OpenBao must stay self-hosted.
- **`ubuntu-slim`:** Use for fast, lightweight jobs (1 vCPU, 5 GB RAM, 15-minute cap). It runs in an unprivileged container with `git`, `gh`, `jq`, `curl`, Node, and Python, but no Docker daemon, no service containers, and no Bun or Go. Public repos pay nothing; private repos use included minutes (roughly $0.002/min after). Use `ubuntu-24.04` for Docker builds, toolchain installs, or jobs that may exceed 15 minutes.

Self-hosted Linux runners share persistent host-level caches for Cargo, rustup, sccache, Bun, npm, Go, uv, the runner tool cache, Playwright browsers, and `CI_LOCAL_CACHE` (used by `actions/local-cache`).

Runners ship with only base OS tools (`gh`, `jq`, Python 3, `curl`, `unzip`, a C toolchain, CMake, Clang, Docker with buildx, Playwright system libraries, `sccache`, and the caches above). Language toolchains (Go, Node.js, Bun, Rust, uv) and CLI scanners are installed per job by the shared workflows (see [Toolchains and tools](#toolchains-and-tools)), matching how GitHub-hosted runners work.

### Toolchains and tools

Versions are pinned in the repository that uses them, and Renovate bumps them; the shared workflows read
the pin and fail or warn without one.

| Toolchain | Pin the workflow reads | Set up by |
| --- | --- | --- |
| Go | `go.mod`: the `toolchain` line, else `go` | `actions/setup-go` (our `setup-go` wrapper); `GOTOOLCHAIN=local` |
| Node.js | `.node-version` (or `.nvmrc`, `package.json` `engines.node`) | `actions/setup-node` (our `setup-node` wrapper) |
| Bun | `package.json` `packageManager` (`bun@x.y.z`) or `engines.bun`, or `.bun-version` | `oven-sh/setup-bun` on GitHub-hosted runners, `actions/bun-pin` on self-hosted |
| Rust | `rust-toolchain.toml` | rustup, through `actions/setup-rust` (rustup itself from a pinned `rustup-init`) |
| Python / uv | `required-version` in `uv.toml` or `pyproject.toml`; `.python-version` | `astral-sh/setup-uv` (our `setup-uv` wrapper) |

CLI tools are pinned in the workflow that installs them, with a SHA-256 per architecture (Renovate
bumps the version and the digests together): actionlint, ShellCheck, Trivy, OpenGrep, osv-scanner and
TruffleHog in `security.yml` and `verify.yml`; Go tools through `go-ci` `tools`; cargo tools through
`rust-ci` `tools` (`taiki-e/install-action`); Python tools through `verify` `uv-tools`
(`uv tool install name==version`).

On the self-hosted runners the tool cache (`RUNNER_TOOL_CACHE`, `/opt/actions-runner/cache/toolcache`)
persists, so a cache hit costs one to three seconds; the setup actions' own GitHub cache uploads are off
there (the package and build caches are on the same disk). `@actions/tool-cache` removes a version's
directory before it extracts into it, so a first install of one version by two jobs at once, or a job
reading it meanwhile, would race. The wrappers take a per-version file lock (`actions/tool-lock`,
`flock`) around the install only; a hit skips the lock. On GitHub-hosted runners the setup actions behave
as usual (their own cache, no lock). `actions/install-tool` is the generic checksummed download into the
same cache.

### Runner pools

Self-hosted Linux runners are split into `heavy` and `light` pools so gates and linters never wait behind builds. Every runner also keeps the base `self-hosted`, `Linux`, and `X64` labels, so workflows requesting only those still run anywhere. When `runs-on` is empty, shared workflows route jobs by pool:

| Pool | Jobs |
| --- | --- |
| `heavy` | `rust-ci`, `docker-build`, `verify`; `bun-ci` `verify` when `playwright-browsers` is set; `go-ci` when `postgres` is set |
| `light` | `pr-gate`, `pr-hygiene`, `pr-comments`, `repo-health`, `package-prune`, `trivy-image-scheduled`, every `security` job; `bun-ci` (`verify` without Playwright, and `build`) and `go-ci` without `postgres` |

Pool routing stays **off** until the `CI_RUNNER_POOLS` repo or org variable is set to `on`. When off, every job requests `["self-hosted","Linux","X64"]`. A caller's explicit `runs-on` always wins. Caller-defined jobs (such as a `changes` or summary job) are not routed automatically; give them `runs-on: [self-hosted, Linux, X64, light]` once pools are active.

Cutover order (requesting a label no runner carries queues until timeout):

1. Merge workflow changes; pinned callers see no behavior change.
2. Roll out pool labels to the runner host and restart each runner when idle until `gh api orgs/ecleangg/actions/runners` shows both `heavy` and `light` runners online.
3. Repin callers to the updated workflow release (still unchanged while `CI_RUNNER_POOLS` is unset).
4. Set `CI_RUNNER_POOLS=on` on one repository, verify a run, then enable it at the org level. Unset or change the variable to roll back immediately without repinning.
5. Once all callers are repinned, switch defaults to `["self-hosted","heavy"]` and `["self-hosted","light"]` and drop the base labels from the runners.

### Deploy runner

Production deploys run on a dedicated deploy-only runner (`self-hosted`, `Linux`, `X64`, `deploy`) in the `deploy` runner group, restricted to deploy workflows on `main`. Deploys never queue behind CI, and CI jobs are never scheduled on it even though it carries the base labels. Never put `deploy` in a CI workflow's `runs-on`; it does not consume a heavy-job slot.

## Heavy-job slots

A runner host executes more concurrent runner lanes than its CPU budget can sustain for heavy builds. Rust builds and tests (`rust-ci`), browser E2E (`bun-ci` with `playwright-browsers`), and Docker builds (`docker-build`) therefore acquire a slot via [`actions/host-slot`](#actionshost-slot) before starting heavy work. At most N heavy jobs run at once on a host; extra jobs wait without burning CPU. Lint, format, secret scans, actionlint, and other light jobs stay fully parallel. Pass `heavy-slots: false` on a workflow to opt out.

Slot counts come from the `CI_HEAVY_SLOTS_LINUX` (default `3`) and `CI_HEAVY_SLOTS_WINDOWS` (default `2`) variables at the repo or org level; `0` disables the limit. A GitHub Actions concurrency group cannot replace this because it holds only one running and one pending job and cancels the rest (`queue: max` has no effect).

## Artifacts

The org is on the free plan: 500 MB of Actions storage, counted in GB-hours over the month (372 GB-hours
for November). When it is used up, every `upload-artifact` fails with `Artifact storage quota has been
hit` until the month turns. Shared workflows keep uploads small and short-lived: PR comment bodies 1 day,
Opengrep reports 1 day, SBOMs 3 days (30 with a release tag), coverage baselines 14 days. Anything else a
repo uploads needs `retention-days` of 1 to 3 (longer only for release artifacts), no build output or
caches, and `if: failure()` for debug reports. `repo-health` deletes artifacts of non-release runs after
3 days when it runs daily.

## The `verify` contract

Every repo has one command named `verify` that runs lint, the format check, the type check and the
tests, and exits non-zero on any failure. CI runs that command; so does a developer before pushing.
How it is spelled is the repo's business (`bun run verify`, `just verify`, `make verify`,
`./scripts/verify`), but the name and the meaning are the same everywhere. Language-native audits
(below) are separate CI jobs, not part of `verify`, because they need the network.

CI always runs everything; it never trusts what ran on a developer machine. The local hooks are in
[local-first.md](local-first.md).

## Native tool first

A shared tool is used only where the language's own tooling cannot do the job. The repos run the
native column themselves.

| Language or artifact | Dependencies | Static analysis | Shared tool |
| --- | --- | --- | --- |
| Rust | `cargo deny` / `cargo audit` | `clippy` | none |
| Go | `govulncheck` | `golangci-lint` (includes `gosec`) | none |
| Python | `pip-audit` / `uv audit` | `ruff` with the `S` rules | none |
| TypeScript, JavaScript (bun) | `bun audit` | Opengrep with the Semgrep TS/JS security rules | `security.yml` `opengrep` |
| Ansible | none | `ansible-lint` (on the runners) | none |
| Dockerfile | n/a | Trivy misconfiguration | `security.yml` `trivy-config` |
| Built or published image | Trivy (OS and language packages, secrets) | n/a | `actions/trivy-image`, `trivy-image-scheduled.yml` |
| GitHub Actions workflows | n/a | actionlint and zizmor | `security.yml` `workflows` |
| Secrets in git history | n/a | TruffleHog, verified only | `security.yml` `secrets` |
| Lockfiles of an ecosystem with no native audit | OSV-Scanner | n/a | `security.yml` `osv` (off by default) |
| Coverage report | n/a | n/a | `actions/coverage-summary` |
| SBOM | n/a | n/a | `actions/sbom` |

## Draft pull requests

- Heavy jobs carry a job-level `if: ${{ !github.event.pull_request.draft }}`. GitHub skips them without
  assigning a runner, so a draft costs nothing. A skipped required check counts as passed.
- `security.yml` runs on drafts: the secret scan and the workflow lint are day-one checks. `osv`,
  `opengrep` and `trivy-config` wait for ready for review.
- The `ready_for_review` event starts full CI. Callers list it in `pull_request.types`.
- A skipped job counts as passed for required checks, so a draft never blocks on them.
- A new push to a pull request cancels that pull request's older runs; every other event (push to `main`, schedule, release, dispatch) gets a run-unique concurrency group and is never canceled or deduplicated. Callers use `group: ${{ github.workflow }}-${{ github.event_name == 'pull_request' && github.event.pull_request.number || github.run_id }}` with `cancel-in-progress: ${{ github.event_name == 'pull_request' }}`. The `repo-health` and `pr-comments` templates serialize per workflow (or branch) and never cancel. The reusables set no `concurrency` of their own (a group shared with the caller's cancels the caller), except `security.yml`.
- `verify.yml` points `UV_TOOL_DIR` and `UV_TOOL_BIN_DIR` at the job's temp directory, so `uv tool install` environments are per job while the wheel cache stays shared. `uvx` builds its throwaway environments inside the shared cache; pin and install tools with `uv tool install <tool>==<version>` instead.

## Changed-files policy

- A pull request checks only what it changes. `actions/changed-files` lists the changed files and
  `filters` decides whether the code steps run at all. Commands use `ci-scope` (format, lint),
  `vitest run --changed "$CI_CHANGES_BASE"` (tests), `ci-rust-packages` (`-p` arguments) and
  `ci-go-packages` (import paths).
- A push checks what changed since the commit the branch was at before it (`github.event.before`;
  `push-diff`), the same way. Jobs reporting a coverage baseline turn that off and check everything.
- Schedules, manual runs, merge queues, forced pushes, new branches, changes touching a lockfile, a
  toolchain pin or tool configuration (built-in list, extended with `full-patterns`), and changes of
  more than `max-files` files (400) check everything.
- A docs-only pull request (nothing matches the `code` filter) skips the steps, but the `Verify` job
  still runs and reports success, so `Verify` is the one check branch protection needs. There is no
  separate summary job: each costs a runner start on a small pool. A repo calling several workflows
  keeps one summary job of its own.
- Audits (`audit` input) are not scoped by changes; they run on every non-draft event.

## Test results

A job that passes records it against the git tree it ran on (`actions/test-results`: job kind, runner
OS, a hash of the inputs that tell jobs apart, and the tree). Another run on the same tree skips its
checks and links the run that passed: the push of a squash-merged pull request (its tree is the
pull request's merge commit), re-runs, manual runs. The caller's commands live in its workflow file,
which is part of the tree, so a changed command is a different tree. Exceptions: schedules always
run, audits always run, and the default branch still runs when it reports a coverage baseline or
(Rust) has no `target` entry for its key yet. `reuse-results: false` turns it off. Entries are in
local-cache's shared scope on the self-hosted runners; GitHub-hosted runners never skip.

## Caching

| What | Where | Details |
| --- | --- | --- |
| Tool caches (cargo, rustup, sccache, bun, npm, go, uv, toolcache, Playwright) | Runner disk, shared by the lanes | Nothing to configure |
| Workspace paths (`cache-paths`, `build-cache-paths`) | `actions/local-cache` | `$CI_LOCAL_CACHE/<owner>/<repo>/<ref>/<key>.tar`; reads the run's own ref first, then the default branch; every ref saves its own entry and `supersedes` keeps only its newest; entries are immutable. A save first makes room for itself: other refs' entries go first, then the default branch's, oldest last use first, until the cache stays under `CI_LOCAL_CACHE_MAX_GB` (40) and the disk keeps `CI_LOCAL_CACHE_MIN_FREE_PCT` (20) percent free with the new entry on it; when that is impossible the save is skipped with a warning. Falls back to `actions/cache` where the variable is unset |
| Rust `target/` | `actions/local-cache` | One entry per job variant (enabled steps, `env`, `tools`, `cache-key`), toolchain and `Cargo.lock`, so jobs building different things (clippy and tests, coverage) never share one. Holds compiled dependencies only: workspace members, incremental state, coverage data and test binaries are trimmed before saving. Restored by every run (same variant and toolchain as fallback); any ref saves when no entry for the exact key exists. sccache covers the rest. Off with `cache-target: false` |
| Test results | `actions/test-results` (local-cache, shared scope) | See [Test results](#test-results) |
| BuildKit layers and `RUN --mount=type=cache` (`docker-build.yml`) | The Docker daemon's BuildKit on the runner | Self-hosted builds use the buildx `docker` driver, so layers and cache mounts persist across branches; the daemon's builder GC bounds disk usage. GitHub-hosted runners use the Actions cache, written from the default branch |
| Trivy vulnerability DB | `$CI_LOCAL_CACHE/trivy-db/<day>` | One download per day per host |
| Scanner binaries (Trivy, actionlint, zizmor, TruffleHog, OSV-Scanner, Opengrep) | `$RUNNER_TOOL_CACHE/eclean-downloads/<sha256>` | Keyed by the pinned digest and re-verified with `sha256sum -c` on every use |

Release jobs set `cache-mode: none`: a release never restores a cache another job could have written.

## Blocking policy

- A pull request fails on a HIGH or CRITICAL finding, or on any actionlint error or zizmor finding of
  severity high, and only on findings the pull request introduces. The baseline is the pull request base
  (the first parent of the merge commit). A push is compared with the commit before it. A run with
  nothing to compare with (`workflow_dispatch`, the first push of a branch) reports and does not fail.
- `schedule` runs list the whole backlog in the job summary and never fail.
- Coverage is report only.
- Secrets: TruffleHog with `--only-verified`; a verified live secret fails the run. The secret itself is
  never printed.
- Severity: OSV reads `database_specific.severity` of the entries (GHSA: LOW, MODERATE, HIGH, CRITICAL),
  and without it the group's highest CVSS base score (7.0 and up is HIGH, 9.0 and up CRITICAL). With
  neither it is UNKNOWN: reported, never blocking. Opengrep blocks on severity ERROR only; WARNING and
  INFO are listed. Trivy blocks on HIGH and CRITICAL.
- Runners: see [Runners](#runners). `security.yml` and every other workflow take `runs-on` to move their jobs.

## Callers

- Every `uses:` is pinned to a full commit SHA with the release as its comment:
  `uses: ecleangg/.github/.github/workflows/bun-ci.yml@<sha> # vX.Y.Z`, where `<sha>` is the commit of
  that release. Org policy rejects anything else. See [Versioning and pinning](#versioning-and-pinning).
- Callers grant each job at least `contents: read`; the catalog below lists any additional permissions a workflow needs. A caller job cannot grant more than the caller workflow's own `permissions`.
- Workflow templates for new repos are in [`workflow-templates/`](../workflow-templates).
- Inside this repository the workflows reference their own actions as `$/.github/actions/<name>`
  (self-repository `uses`, which resolves to this repository at the commit that is running, also when a
  caller in another repository called the workflow); callers always use the full
  `ecleangg/.github/.github/actions/<name>@<sha>`. A workflow here never pins this repository by SHA.
- The workflows use current GitHub Actions syntax: YAML anchors, `case()`, `parallel:` steps,
  `concurrency.queue: max`, job `cache-mode`, `$/` paths. actionlint 1.7.12 does not know some of these
  keys; `config/actionlint.yaml` ignores exactly those messages and nothing else (see [Central config](#central-config)).

## Catalog

### Reusable workflows

`ecleangg/.github/.github/workflows/<file>@<sha> # <ref>`. Every workflow has the input `runs-on`
(default empty: `ubuntu-slim` or `ubuntu-24.04` in a public repository, else `["self-hosted","Linux","X64"]`
plus the pool label when `CI_RUNNER_POOLS` is `on`, see [Runner pools](#runner-pools)); it is not repeated in the tables below. `outputs.result` of
`bun-ci`, `rust-ci`, `go-ci` and `verify` is `success` or `failure`.

#### bun-ci

`bun-ci.yml`: Bun/TypeScript. Jobs `verify` (install, format, lint and typecheck in parallel, tests,
extra, audit, coverage) and `build` (when `build` is set), in parallel.
Permissions: `contents: read`, `packages: read`, `actions: read` (coverage baseline). The coverage comment
is posted by [`pr-comments`](#pr-comments).

| Input | Default | Meaning |
| --- | --- | --- |
| `working-directory` | `.` | Bun project directory |
| `bun-version-file` | `package.json` | File the Bun version is read from (`setup-bun` on GitHub-hosted runners, `actions/bun-pin` on self-hosted) |
| `node-version-file` | `.node-version` | File the Node.js version is read from, relative to `working-directory`; the runners have no Node.js |
| `node-version` | `lts/*` | Node.js version when `node-version-file` is missing (with a warning to pin it) |
| `registries` | empty | setup-bun `registries`, e.g. `@ecleangg:https://npm.pkg.github.com/\|$NODE_AUTH_TOKEN` (the workflow token) |
| `forgejo-npm` | `false` | Read `@ecleangg` packages from our Forgejo registry: `NODE_AUTH_TOKEN` becomes the read-only token in OpenBao (`kv/ci/npm-read/forgejo-registry`, through the `ci-npm-read` role), so pull requests can install them too. Set `registries` to `@ecleangg:https://git.eclean.gg/api/packages/ecleangg/npm/\|$NODE_AUTH_TOKEN`. The caller's job needs `id-token: write` (every `bun-ci` job asks for it) |
| `install` | `bun install --frozen-lockfile` | Install command |
| `env` | empty | `NAME=value` lines exported to every step (no secrets) |
| `filters` | `code: * !*.md !docs/* !LICENSE* ...` | `actions/changed-files` filters; steps run only when `code` matches |
| `full-patterns` | empty | Extra globs that make a pull request check everything |
| `format` | empty | Format check, e.g. `ci-scope --full "bun run format:check" -- bunx oxfmt --check` |
| `lint` | empty | Lint command(s) |
| `typecheck` | empty | Type check command(s) |
| `playwright-browsers` | empty | Browsers to install before the tests (system libraries are on the runner) |
| `test` | empty | Test command(s) |
| `extra` | empty | More checks after the tests (multi-line script) |
| `audit` | empty | Dependency audit; every non-draft event |
| `coverage-file` | empty | Coverage report for `actions/coverage-summary`; empty: none |
| `coverage-format` | `lcov` | `lcov`, `go` or `vitest-json` |
| `coverage-name` | repository name | Comment header and baseline artifact name |
| `cache-paths` | empty | Workspace paths kept between verify runs (`.svelte-kit`, `node_modules/.cache`) |
| `build` | empty | Build command(s); empty skips the build job |
| `build-cache-paths` | empty | Workspace paths kept between build runs |
| `reuse-results` | `true` | Skip the checks when the job already passed on the same tree ([Test results](#test-results)) |
| `verify-timeout-minutes` | `30` | Verify job limit |
| `build-timeout-minutes` | `20` | Build job limit |

```yaml
jobs:
  ci:
    permissions:
      contents: read
      packages: read
      actions: read
    uses: ecleangg/.github/.github/workflows/bun-ci.yml@<sha> # <ref>
    with:
      lint: bunx oxlint
      typecheck: bun run typecheck
      test: bunx vitest run --changed "$CI_CHANGES_BASE"
```

#### rust-ci

`rust-ci.yml`: Rust workspace. Format, clippy and tests on the affected members, extra checks, audit,
and the `CI` job. Toolchain from `rust-toolchain.toml` through rustup, rustc behind sccache. Every step
runs in bash, so a Windows runner works too (`runs-on: '["self-hosted","Windows","X64"]'`, Git Bash).
Permissions: `contents: read`; with `coverage` also `actions: read` (the job requests it, so the caller
must grant it). The coverage comment is posted by [`pr-comments`](#pr-comments).

| Input | Default | Meaning |
| --- | --- | --- |
| `working-directory` | `.` | Workspace root |
| `env` | empty | `NAME=value` lines (no secrets) |
| `filters` | `code: * !*.md ...` | `actions/changed-files` filters |
| `full-patterns` | empty | Extra globs that make a pull request check everything |
| `prepare` | empty | Multi-line script right after the checkout, before the workspace is read (a sibling checkout path dependencies need); `GH_TOKEN` holds the job's token, the `env` lines are not set yet |
| `setup` | empty | Multi-line script after the toolchain, before format and lint (`bun install --frozen-lockfile`, code generation) |
| `tools` | empty | Comma-separated cargo tools for `taiki-e/install-action`, e.g. `cargo-nextest,cargo-deny` |
| `postgres` | empty | Postgres image for the tests (`DATABASE_URL` is set for the test and extra steps) |
| `compose-file` | empty | Compose file (relative to `working-directory`): `docker compose up -d --wait` before the tests, `down -v` at the end |
| `compose-profiles` | empty | Comma- or space-separated profiles to enable |
| `compose-project` | `<repo>-<run id>-<job>` | Compose project name (`COMPOSE_PROJECT_NAME`, lowercased) so parallel runs do not collide |
| `concurrency-group` | empty | Makes `Verify` jobs sharing the group wait for each other (one running, one pending, older pending ones are cancelled); for Compose files with fixed container names or ports |
| `format` | `cargo fmt --all --check` | Format check |
| `lint` | `cargo clippy $PACKAGES --all-targets --locked -- -D warnings` | `$PACKAGES` is `-p a -p b` or `--workspace` |
| `test` | `cargo test $PACKAGES --locked` | Test command |
| `extra` | empty | More checks (multi-line script) |
| `coverage` | empty | Command writing an lcov file after the tests, e.g. `cargo llvm-cov $PACKAGES --locked --lcov --output-path lcov.info` |
| `coverage-file` | `lcov.info` | The lcov file, for `actions/coverage-summary` |
| `coverage-name` | repository name | Name of the coverage comment and baseline artifact |
| `audit` | empty | e.g. `cargo deny check advisories`; every non-draft event |
| `cache-target` | `true` | Keep `target/` between runs |
| `bun-version-file` | empty | Pins the Bun the `setup` uses (`packageManager`/`engines.bun` in a package.json, or `.bun-version`), via `actions/bun-pin`; empty: no Bun |
| `node-version-file` | empty | Pins the Node.js the `setup` uses (`.node-version`, `.nvmrc`); empty: no Node.js |
| `cache-key` | empty | Extra part of the `target` and result keys, for jobs that differ only in their commands |
| `reuse-results` | `true` | Skip the checks when this job variant already passed on the same tree |
| `timeout-minutes` | `45` | Job limit |

```yaml
jobs:
  ci:
    permissions:
      contents: read
      actions: read
    uses: ecleangg/.github/.github/workflows/rust-ci.yml@<sha> # <ref>
    with:
      setup: bun install --frozen-lockfile
      tools: cargo-nextest,cargo-deny,cargo-llvm-cov
      compose-file: compose.test.yml
      compose-profiles: test
      concurrency-group: api-rs-compose
      test: cargo nextest run $PACKAGES --locked
      coverage: cargo llvm-cov nextest $PACKAGES --locked --lcov --output-path lcov.info
      audit: cargo deny check advisories
```

#### go-ci

`go-ci.yml`: Go module. gofmt on changed files, vet, lint and tests on the affected packages, extra
checks, audit, and the `CI` job. Go is the version `go.mod` pins, from the `setup-go` action. Permissions: `contents: read`.

| Input | Default | Meaning |
| --- | --- | --- |
| `working-directory` | `.` | Module root |
| `env` | empty | `NAME=value` lines (no secrets) |
| `filters` | `code: * !*.md ...` | `actions/changed-files` filters |
| `full-patterns` | empty | Extra globs that make a pull request check everything |
| `tools` | empty | `go install` targets pinned to a version, e.g. `golang.org/x/vuln/cmd/govulncheck@v1.1.4`. Built once per tool list and Go version, then restored from the runner cache (`actions/cache` on GitHub-hosted runners) |
| `postgres` | empty | Postgres image for the tests (`DATABASE_URL` is set for the test and extra steps) |
| `format` | gofmt on changed files (`ci-scope --ext go`) | Format check |
| `lint` | `go vet $PACKAGES` | `$PACKAGES` is the affected packages or `./...` |
| `test` | `go test -race $PACKAGES` | Test command |
| `extra` | empty | More checks (multi-line script) |
| `audit` | empty | e.g. `govulncheck ./...`; every non-draft event |
| `coverage-file` | empty | Go coverage profile (`-coverprofile`) for `actions/coverage-summary` |
| `coverage-name` | repository name | Coverage comment and baseline artifact name |
| `reuse-results` | `true` | Skip the checks when the job already passed on the same tree ([Test results](#test-results)) |
| `timeout-minutes` | `30` | Job limit |

```yaml
jobs:
  ci:
    permissions:
      contents: read
      actions: read # Coverage baseline.
    uses: ecleangg/.github/.github/workflows/go-ci.yml@<sha> # <ref>
    with:
      tools: golang.org/x/vuln/cmd/govulncheck@v1.1.4
      audit: govulncheck ./...
```

#### verify

`verify.yml`: repos whose checks are one command (Ansible, Compose, config, docs). Runs after
`actions/changed-files`, so the command can use `ci-scope`, `CI_CHANGES_FULL` and `CI_CHANGES_FILES`.
Permissions: `contents: read`.

| Input | Default | Meaning |
| --- | --- | --- |
| `working-directory` | `.` | Directory the command runs in |
| `command` | empty | Verify command (multi-line script); empty picks `bun run verify`, `cargo xtask verify` or `make verify`, in that order |
| `env` | empty | `NAME=value` lines (no secrets) |
| `filters` | `code: * !LICENSE* !.github/ISSUE_TEMPLATE/*` | `actions/changed-files` filters; the command runs only when `code` matches |
| `full-patterns` | empty | Extra globs that make a pull request check everything |
| `toolchains` | detected | `go`, `rust`, `bun`, `node`, `uv` to set up; empty: those whose pin files exist |
| `uv-tools` | empty | `uv tool install` arguments, one tool per line, pinned (`ansible-lint==26.11.0 --with-executables-from ansible-core`) |
| `shellcheck` | `false` | Put the pinned ShellCheck on PATH |
| `cache-paths` | empty | Workspace paths kept between runs |
| `cache-key` | `**/*.lock` | `hashFiles` pattern keying `cache-paths` |
| `reuse-results` | `true` | Skip the checks when the job already passed on the same tree ([Test results](#test-results)) |
| `timeout-minutes` | `20` | Job limit |

```yaml
jobs:
  verify:
    permissions:
      contents: read
    uses: ecleangg/.github/.github/workflows/verify.yml@<sha> # <ref>
    with:
      command: make verify
```

#### docker-build

`docker-build.yml`: builds an image without pushing it (pull request check) and scans it with
`actions/trivy-image`. Needs Docker. One build: the tarball is scanned and, with `smoke`, loaded and
smoke-tested, so the scanned image is the tested image. Publishing is [`image-publish.yml`](#image-publish).
Permissions: `contents: read`.

| Input | Default | Meaning |
| --- | --- | --- |
| `name` | required | Image name, for the cache directory and the summary |
| `context` | `.` | Build context |
| `file` | `Dockerfile` | Dockerfile, relative to the repository root |
| `target` | empty | Build stage |
| `build-args` | empty | Newline-separated build arguments (no secrets) |
| `filters` | `image: * !*.md ...` | The build runs only when `image` matches |
| `packages-secret` | `false` | Pass the workflow token as the BuildKit secret `github_packages_token` |
| `forgejo-npm` | `false` | Pass a read-only Forgejo token from OpenBao (`kv/ci/npm-read/forgejo-registry`, role `ci-npm-read`) as the BuildKit secret `forgejo_packages_token`, to install `@ecleangg` packages from git.eclean.gg. The caller's job needs `id-token: write` (the job asks for it, so every caller must grant it when it re-pins) |
| `scan` | `true` | Scan the built image (HIGH and CRITICAL fail) |
| `ignore-file` | `.trivyignore` | The scan's ignore file, every entry with a reason; one per image in a repo with several |
| `reproducible` | `false` | `SOURCE_DATE_EPOCH` (commit time) as a build argument and rewritten layer timestamps, as `image-publish.yml` builds |
| `smoke` | empty | Shell command run after the scan with the image loaded into Docker as `<name>:ci`, that reference in `IMAGE_REF` |
| `smoke-artifact` | empty | Path glob uploaded (1 day) after the smoke command, pass or fail |
| `remote-builder` | `false` | Build on the CI's buildkitd ([`actions/remote-builder`](#actionsremote-builder)) |
| `heavy-slots` | `true` | Queue for a [heavy-job slot](#heavy-job-slots) before the build |
| `timeout-minutes` | `45` | Job limit |

```yaml
jobs:
  image:
    permissions:
      contents: read
      packages: read
    uses: ecleangg/.github/.github/workflows/docker-build.yml@<sha> # <ref>
    with:
      name: booky
```

#### image-publish

`image-publish.yml`: the one way images are published. Builds once, pushes by digest untagged with SLSA v1
provenance (`mode=max`) and an SBOM, scans that digest with `actions/trivy-image` and smoke-tests it, and
only if both pass adds the tags (`docker buildx imagetools create`, a registry-side copy: same digest,
attestations stay), checks the digest is unchanged and the provenance is attached, then signs with cosign
(keyless) and verifies. A vulnerable or broken image is never tagged; its untagged digest stays in the
registry for `package-prune`. A tarball is not scanned instead because the docker exporter cannot export an
image index and Trivy does not read an OCI archive: the pushed digest is what gets the tags, so it is what
is scanned.

SLSA Build L3, for ghcr.io and for a registry with the `registry_username` and `registry_password` secrets: no
job that can request an OIDC token runs code from the caller. Four jobs, each with its own permissions:

| Job | Permissions | Runs |
| --- | --- | --- |
| `build` | `contents: read`, `packages: write`, `id-token: write` | Checkout, tag rules, the `forgejo-npm` login, the BuildKit build and push by digest. No caller command |
| `verify` | `contents: read`, `packages: read` | Trivy and the caller's `smoke`. Failing stops everything after it |
| `release` | `packages: write`, `id-token: write` | Registry-side tag copy and the cosign signature. No checkout, no caller command |
| `after-release` | `contents: read`, `packages: read` | The caller's `verify` command, when set |

The signing job's only inputs from the caller are the digest, image name and tags that `build` output, checked
for shape before use. The certificate still names this workflow, so the `cosign verify` below is unchanged.
Residual risk: `build` holds `id-token: write` for the OpenBao logins, and a job's permissions cannot depend on
a caller's inputs. The caller's Dockerfile runs inside BuildKit's containers, which are not given the runner's
`ACTIONS_ID_TOKEN_REQUEST_*` variables, and no caller command runs in `build`; what remains is a BuildKit or
container escape. A token from `build` would need the OpenBao audience or this workflow's identity, and the
signature is made only in `release`.

A registry that is not ghcr.io and has no `registry_password` (git.eclean.gg with the OpenBao login) is not
split: its login needs `id-token` in the job that pulls, so `build` also scans, smokes, tags, signs and runs
`verify`, as one job, and `verify`, `release` and `after-release` are skipped. That path has no SLSA L3
isolation: the caller's `smoke` and `verify` commands run in a job that holds `id-token: write`. Passing
`registry_username` and `registry_password` puts a caller on the split path.

The workflow is public and holds no secret. Defaults are for a public repo: `ghcr.io` with the workflow
token, on a GitHub-hosted runner. A private repo publishes to Forgejo on the self-hosted pool: `registry:
git.eclean.gg` and `runs-on: ''`; the registry login is then fetched from OpenBao inside the workflow (role
`ci-<repo>`, `kv/ci/<repo>/forgejo-registry`; the role is bound to the caller's repository and ref, not to a
workflow) unless the `registry_username` and `registry_password` secrets are passed.

Caller permissions: `contents: read`, `packages: write` (ghcr.io), `id-token: write` (cosign, OpenBao). No
`attestations: write`: the provenance is BuildKit's and the signature cosign's. Callers trigger on release
tags (`push: tags: ['v*']`) or `workflow_dispatch`, or after [`version`](#version) on a push to the default
branch (see [Versioning and pinning](#versioning-and-pinning)): version tags only from a release, commit
tags for every other merge, nothing for pull requests.

| Input | Default | Meaning |
| --- | --- | --- |
| `runs-on` | `ubuntu-24.04` | Runner label or JSON array. Empty: the self-hosted Linux pool (`heavy` with `CI_RUNNER_POOLS` on) |
| `registry` | `ghcr.io` | Or `git.eclean.gg` |
| `image` | `<registry>/<owner>/<repo>` | Image name with registry |
| `context`, `file`, `target` | `.`, `Dockerfile`, empty | Build |
| `build-args` | empty | Newline-separated, no secrets |
| `packages-secret` | `false` | The workflow token as BuildKit secret `github_packages_token` |
| `forgejo-npm` | `false` | A read-only Forgejo token from OpenBao (role `ci-npm-read`) as BuildKit secret `forgejo_packages_token`. Needs `id-token: write` |
| `ref` | triggering commit | Commit to build (a `workflow_run` caller passes `head_sha`) |
| `tags-mode` | `auto` | `commit`: `sha-<short>` and the branch name (`main`); `release`: `X.Y.Z`, `X.Y`, `X`, `latest` and `sha-<short>` from `version`; `auto`: by event (a `v*` tag push gets the version tags) |
| `version` | empty | The release version for `tags-mode: release` (no prefix) |
| `tags` | by `tags-mode` | `docker/metadata-action` rules replacing the mode's defaults; `type=raw,value=...` for explicit tags. A 0.x version gets no bare `0` |
| `sha-tag-long` | `false` | Also `sha-<40 characters>` |
| `labels` | empty | Extra `key=value` image labels |
| `reproducible`, `source-date-epoch` | `false`, commit time | `SOURCE_DATE_EPOCH`, rewritten layer timestamps, pinned created label |
| `layer-compression` | `zstd` | Or `gzip` |
| `cache-scope` | repo name | GitHub Actions cache scope on hosted runners (self-hosted daemons keep their own cache) |
| `ignore-file` | `.trivyignore` | Trivy ignore file, every entry with a reason |
| `smoke` | empty | Shell command on the pushed digest before tagging, in the `verify` job (no `id-token`; the `build` job on the OpenBao registry login): `IMAGE_REF` (`<image>@<digest>`, already pulled), `IMAGE`, `DIGEST`, `TAG` |
| `smoke-artifact` | empty | Path glob uploaded (3 days) after the smoke command |
| `verify` | empty | Shell command after tagging and signing, in the `after-release` job (no `id-token`; the `build` job on the OpenBao registry login): `IMAGE`, `DIGEST`, `TAGS` |
| `concurrency-group` | `image-publish-<repo>-<ref>` | Runs queue, never cancel |
| `remote-builder` | `false` | Build on the CI's buildkitd ([`actions/remote-builder`](#actionsremote-builder)) |
| `heavy-slots` | `true` | [Heavy-job slot](#heavy-job-slots) before the build |
| `timeout-minutes` | `90` | Limit of each job |

Secrets (all optional): `forgejo_packages_token` (replaces the `forgejo-npm` fetch), `registry_username`,
`registry_password` (replace the OpenBao registry login, and put the run on the split path). Outputs: `digest`, `image`, `tags`.

Verify a signature: `cosign verify <image>@<digest> --certificate-identity-regexp
'^https://github\.com/ecleangg/\.github/\.github/workflows/image-publish\.yml@'
--certificate-github-workflow-repository ecleangg/<repo> --certificate-oidc-issuer
https://token.actions.githubusercontent.com`.

```yaml
jobs:
  publish:
    permissions:
      contents: read
      packages: write
      id-token: write
    uses: ecleangg/.github/.github/workflows/image-publish.yml@<sha> # <ref>
    with:
      registry: git.eclean.gg
      runs-on: ''
      forgejo-npm: true
```

On a push to the default branch, run `version` first and publish after it:

```yaml
jobs:
  version:
    permissions: { contents: write, pull-requests: read }
    uses: ecleangg/.github/.github/workflows/version.yml@<sha> # <ref>
  publish:
    needs: version
    if: github.event_name == 'push'
    permissions: { contents: read, packages: write, id-token: write }
    uses: ecleangg/.github/.github/workflows/image-publish.yml@<sha> # <ref>
    with:
      tags-mode: ${{ needs.version.outputs.released == 'true' && 'release' || 'commit' }}
      version: ${{ needs.version.outputs.version }}
```

#### pr-gate

`pr-gate.yml`: draft and changed-files gate for a repo with several CI jobs. Call it first and make the
heavy jobs `need` it. On a draft the gate job is skipped, so are the jobs that need it. Permissions:
`contents: read`.

| Input | Default | Meaning |
| --- | --- | --- |
| `filters` | `code: * !*.md ...` | `name: glob !glob` lines |
| `full-patterns` | empty | Extra globs that make a pull request run everything |

| Output | Meaning |
| --- | --- |
| `run-full` | `true` when the gate ran (any event but a draft pull request) |
| `full` | `true` when everything has to be checked |
| `reason` | Why `full` is true, or `changed files` |
| `matches` | JSON object, one boolean per filter name |

```yaml
jobs:
  gate:
    permissions:
      contents: read
    uses: ecleangg/.github/.github/workflows/pr-gate.yml@<sha> # <ref>
    with:
      filters: |
        rust: crates/** Cargo.*
  rust:
    needs: gate
    if: ${{ fromJSON(needs.gate.outputs.matches).rust }}
    uses: ./.github/workflows/rust.yml
```

#### security

`security.yml`: secret scan, workflow lint, OSV, Opengrep, Trivy misconfiguration. Runs on drafts for
`workflows` and `secrets`; the other three wait for ready for review. Concurrency cancels superseded
pull request runs. Permissions: `contents: read`.

| Input | Default | Meaning |
| --- | --- | --- |
| `workflows` | `true` | actionlint and zizmor over `.github/workflows` and `.github/actions` |
| `secrets` | `true` | TruffleHog `--only-verified`, full history on `schedule`, the PR or push range otherwise |
| `osv` | `false` | OSV-Scanner over lockfiles (recursive), head against base, by (ecosystem, package, vulnerability) |
| `opengrep` | `false` | Opengrep with the Semgrep TypeScript and JavaScript security rules |
| `trivy-config` | `false` | Trivy misconfiguration scan of Dockerfiles, HIGH and CRITICAL |
| `path` | `.` | Directory to scan, relative to the repo root |
| `exclude` | empty | Newline-separated directories, relative to `path`, skipped by osv, opengrep and trivy-config |
| `baseline` | `true` | `false`: every finding blocks (used by the self-test) |
| `report-only` | `false` | Report, never fail |
| `concurrency-key` | empty | Suffix of the concurrency group, for callers that call the workflow twice |

Outputs: `workflows-blocking`, `secrets-blocking`, `osv-blocking`, `opengrep-blocking`,
`trivy-config-blocking` (counts). The self-hosted lane is x64: the scanners do not run on arm.

The Opengrep rules are the Semgrep rules repository at a pinned commit, checked out into
`.opengrep-rules` during the run (sparse: only the `typescript` and `javascript` rule directories). They fall under the Semgrep Rules License v1.0 (internal business
use): never commit them or copy them anywhere. Opengrep has no telemetry and no `--metrics` flag.

```yaml
name: Security
on:
  pull_request:
    types: [opened, synchronize, reopened, ready_for_review]
  push:
    branches: [main]
  schedule:
    - cron: "17 4 * * 1"
  workflow_dispatch:
permissions:
  contents: read
jobs:
  security:
    permissions:
      contents: read
    uses: ecleangg/.github/.github/workflows/security.yml@<sha> # <ref>
    with:
      opengrep: true # TypeScript or JavaScript in the repo
      trivy-config: true # Dockerfiles in the repo
      exclude: |
        vendor
```

#### trivy-image-scheduled

`trivy-image-scheduled.yml`: pulls a published image and reports the full backlog; never fails. An image on
`ghcr.io` is pulled with the workflow token; any other (our Forgejo registry, `git.eclean.gg`) with the login
in OpenBao at `kv/ci/<repo>/forgejo-registry`, read through the repo's `ci-<repo>` role.
Permissions: `contents: read`, `packages: read`, `id-token: write`.

| Input | Default | Meaning |
| --- | --- | --- |
| `image` | required | Image reference or `@sha256` digest |
| `ignore-file` | `.trivyignore` | Path in the caller's repo; listed findings are not reported |

```yaml
on:
  schedule:
    - cron: "37 5 * * *"
jobs:
  scan:
    permissions:
      contents: read
      packages: read
      id-token: write # the OpenBao login for a Forgejo image
    uses: ecleangg/.github/.github/workflows/trivy-image-scheduled.yml@<sha> # <ref>
    with:
      image: git.eclean.gg/ecleangg/api-rs:latest
```

#### pr-hygiene

`pr-hygiene.yml`: Conventional Commits title check, automatic labels (when the repo has
`.github/labeler.yml`), for private repos without rulesets. No
checkout and no third-party actions besides the labeler. Runs on drafts. Call it on `pull_request` with
types `opened, edited, synchronize, reopened, ready_for_review, labeled, unlabeled`. Permissions:
`contents: read`, `pull-requests: write` (the title job reads the changed files with `pull-requests: read`).

| Input | Default | Meaning |
| --- | --- | --- |
| `types` | empty: `config/pr-title-types.txt` | Allowed Conventional Commits types; set it only to narrow or replace the org-wide list |
| `require-lowercase` | `true` | Subject starts with a lowercase letter |
| `product-paths` | empty | Globs (`**`, leading `!` excludes) of the files that are the repository's product; a pull request changing one needs a type from `product-types` |
| `product-types` | `feat,fix` | Types allowed when `product-paths` match (`!` is fine) |
| `labeler` | `true` | Run `actions/labeler` when `.github/labeler.yml` exists |

```yaml
jobs:
  hygiene:
    permissions:
      contents: read
      pull-requests: write
    uses: ecleangg/.github/.github/workflows/pr-hygiene.yml@<sha> # <ref>
```

#### version

`version.yml`: versions a repository from its pull requests with GitHub's tags and releases only: the
workflow token, no GitHub App, no secrets store. See [Versioning and pinning](#versioning-and-pinning)
for the model. Call it on `pull_request` (types `opened, edited, synchronize, reopened,
ready_for_review, closed`) and on `push` to the default branch, from one job. Permissions:
`contents: write`, `pull-requests: read`. Public repositories run it on `ubuntu-slim`, private ones on
the self-hosted pool (the job needs only `bash` and `gh`); fork pull requests
are skipped.

| Input | Default | Meaning |
| --- | --- | --- |
| `tag-prefix` | `v` | Tag prefix; several products in one repo use one caller each with `app-v`, `lib-v` |
| `initial-version` | `1.0.0` | First release, when no tag with the prefix exists |
| `minor-types` | `feat` | Types that bump the minor version |
| `patch-types` | `fix,perf,revert` | Types that bump the patch version |
| `draft` | `false` | Create the release as a draft and leave it one, for a caller that attaches assets first (below); `false` publishes at once |
| `version` | empty | An explicit version for a product whose version is declared in a file (an image's `image.yml`, `1.2.3-r2`): no bump is computed, the tag is `tag-prefix` plus the version (`<name>/v`), nothing is released when the tag exists, the notes are the merged pull request's, and it is not marked latest. One caller per product |

Outputs: `released` (`true` when this run published, or the commit was already released), `version`
(without the prefix; on a pull request the preview), `tag`, `bump` (`major`, `minor`, `patch`,
`none`), `previous-tag`, `release-id` and `draft` (`true` while the release is a draft).

```yaml
jobs:
  version:
    permissions:
      contents: write
      pull-requests: read
    uses: ecleangg/.github/.github/workflows/version.yml@<sha> # <ref>
  publish:
    needs: version
    if: github.event_name == 'push' && needs.version.outputs.released == 'true'
    # build and publish ${{ needs.version.outputs.version }}
```

#### version-publish

`version-publish.yml`: publishes the draft release `version` made with `draft: true`. Inputs: `release-id`
(required, the `release-id` output), `latest` (default `true`; `false` for a per-product tag prefix),
`runs-on`. Permissions: `contents: write`.

Immutable releases take no asset after they are published, so a caller that has assets (an SBOM, an
installer, checksums) goes draft, attach, publish:

```yaml
jobs:
  version:
    permissions: { contents: write, pull-requests: read }
    uses: ecleangg/.github/.github/workflows/version.yml@<sha> # <ref>
    with:
      draft: true
  build:
    needs: version
    if: needs.version.outputs.released == 'true'
    permissions: { contents: write }
    runs-on: ubuntu-slim
    steps:
      # ... build, then attach to the draft (the tag exists already):
      - run: gh release upload "$TAG" dist/* --clobber
        env: { GH_TOKEN: "${{ github.token }}", TAG: "${{ needs.version.outputs.tag }}" }
  publish-release:
    needs: [version, build] # every job that must succeed first
    if: ${{ !cancelled() && needs.version.outputs.draft == 'true' && !contains(needs.*.result, 'failure') && !contains(needs.*.result, 'cancelled') }}
    permissions: { contents: write }
    uses: ecleangg/.github/.github/workflows/version-publish.yml@<sha> # <ref>
    with:
      release-id: ${{ needs.version.outputs.release-id }}
```

`version` makes the tag first and the release as a draft; if any job fails the draft stays, nothing is
published and the tag stays where it was made, so a rerun of the run finds both and goes on (a rerun
never makes a second tag or release). Image and npm version tags can use the tag from the start.
A caller without assets leaves `draft` off and `version` publishes at once.

#### repo-health

`repo-health.yml`: weekly housekeeping in four independent jobs, each turned off by a boolean input
(all default on). Packages are no longer pruned here: see [package-prune](#package-prune).
It opens no issue. Call it from a weekly `schedule` and `workflow_dispatch`.

| Job | Input | Does |
| --- | --- | --- |
| `files` | `files` | Job-summary table of standard files in the repo, inherited from the org `.github` repo, or missing (never fails) |
| `stale` | `stale` | `actions/stale`: warning comment, then closes; drafts included |
| `runs` | `runs` | Deletes logs (run metadata stays) of runs older than `max-age-days`, and artifacts: `artifact-max-age-days` for non-release runs, `max-age-days` for release runs |
| `caches` | `caches` | Deletes Actions caches not accessed for `cache-max-age-days` |

Job permissions: `contents: read` everywhere, `issues: write`, `pull-requests: write` and `id-token: write`
(`stale`), `actions: write` (`runs`, `caches`). The caller grants the union: `contents: read`, `issues: write`,
`pull-requests: write`, `actions: write`, `id-token: write`.

`stale` runs as `eclean-ci[bot]`: it authenticates to OpenBao with the job's OIDC token (role `ci-<repository
name without a leading dot>`, bound to `refs/heads/main`, so call it from a schedule or dispatch on the
default branch) and mints an app token. Without the role, it falls back to the workflow token (using the
`issues` and `pull-requests` grants) and notes that in the job summary. Logs, artifacts, and caches
are deleted with the workflow token.

| Input | Default | Meaning |
| --- | --- | --- |
| `dry-run` | `false` | `runs`, `caches` and `stale` only list what they would delete or mark |
| `files`, `stale`, `runs`, `caches` | `true` | Turn a job off |
| `days-before-stale` | `90` | Inactivity before the warning |
| `days-before-close` | `14` | Days after the warning before it is closed |
| `exempt-labels` | `pinned,security,keep` | Never marked stale |
| `max-age-days` | `7` | Age after which run logs, and the artifacts of release runs, are deleted |
| `artifact-max-age-days` | `3` | Age after which artifacts of non-release runs are deleted. Call the workflow daily so this holds |
| `release-ref-pattern` | version-like name | Extended regex on the run's branch or tag name (`v1.2.3`, `desktop-v1.2.3`): matching runs are release runs |
| `lookback-days` | `14` | Runs visited: created up to this many days before the cutoff (`0`: all). Keeps a weekly run from re-requesting logs already deleted |
| `max-deletions` | `1000` | Cap on log and artifact deletions per run (API rate limits); the next run continues |
| `cache-max-age-days` | `3` | Days without access after which a cache is deleted |
| `packages`, `package-names`, `keep-versions` | | Deprecated and ignored (the `packages` job is gone); callers that still pass them keep working |

Runs are limited by the API to 1000 results per query; the job
continues below the oldest run it saw, up to five queries.

```yaml
on:
  schedule:
    - cron: "41 5 * * 1"
  workflow_dispatch:
jobs:
  health:
    permissions:
      contents: read
      issues: write
      pull-requests: write
      actions: write
      id-token: write
    uses: ecleangg/.github/.github/workflows/repo-health.yml@<sha> # <ref>
```

#### package-prune

`package-prune.yml`: keeps only the latest version of each container image and npm package of the org,
plus everything still in use, and deletes the rest. One job; replaces the `packages` job of
`repo-health.yml`, which ignored production pins and deleted versions part by part.

- **KEEP** the newest build per image (newest `keep-latest` builds by creation time, and any build carrying
  `latest`), and the newest npm version(s); every container build pinned by production, found as
  `ghcr.io/<org>/<name>:<tag>@sha256:<digest>` (also tag-only and bare references) in
  `<org>/containers` (`podman/stacks`) and `<org>/playbooks`; every npm version a consumer lockfile locks
  (`bun.lock`, `package-lock.json`, `pnpm-lock.yaml`, `yarn.lock`), or the highest published version a
  `package.json` range resolves to when no lockfile covers it, in every non-archived repository of the org;
  anything younger than `min-age-hours`.
- **DELETE** everything else, a container as a whole build: the tagged index, platform images, the buildx
  attestation manifest, the cosign bundle and the referrers fallback-tag index `sha256-<digest>` go
  together, found by walking the registry manifests (not by timestamps). A part reachable from a kept
  build is never deleted. Unreachable untagged versions older than `min-age-hours` are orphans and go too.
- **Fails closed.** Nothing is deleted, for any package of the run, when a pin source cannot be read or is
  empty, a pinned digest or tag is not in the registry (the run names it), a registry call fails, the
  image has no tagged build, or a package has no pin while `require-pins` is on. A build with any part
  younger than `min-age-hours` waits. At most `max-deletions` versions per run; builds are never split,
  the next run continues. Before and after deleting, the kept manifests are read from the registry.
- **Report.** The job summary has a KEEP / DELETE / DEFER table with a reason per version and the commands
  to restore every deleted version (GitHub restores a deleted package version for 30 days).
- **Dry run by default.**

Identities: the pin sources are read as eclean-ci[bot] with `contents: read` on every repository the app
is installed on (OpenBao role `ci-<repository>`, bound to `refs/heads/main`: call it from a schedule,
`workflow_dispatch` or `workflow_run` on the default branch). Without the app token the run stops with an
error. Versions are listed and deleted, and the registry is read, with the workflow token
(`packages: write`, for packages linked to the repository).

Permissions: `contents: read`, `packages: write`, `id-token: write`.

| Input | Default | Meaning |
| --- | --- | --- |
| `packages` | required | `container:<name>` / `npm:<name>` lines (npm without the scope: `npm:ui` is `@ecleangg/ui`) |
| `dry-run` | `true` | Only report |
| `keep-latest` | `1` | Newest builds (npm: versions) kept per package |
| `max-deletions` | `20` | Most versions deleted per run |
| `min-age-hours` | `2` | Nothing younger is deleted (publishes in flight) |
| `pin-repos` | empty | `owner/repo[:path]` lines scanned for container references; default `<org>/containers:podman/stacks` and `<org>/playbooks` |
| `consumer-repos` | `*` | `owner/repo` lines whose manifests and lockfiles pin npm versions; `*`: every non-archived repository of the org |
| `require-pins` | `true` | Abort when a container package has no pin |

Call it daily and after each publish. A publishing repository adds `.github/workflows/package-prune.yml`
(the workflow name below is the `name:` of its publish workflow). Scheduled and `workflow_run` runs are
dry runs until the repository variable `PACKAGE_PRUNE_LIVE` is `true`; `workflow_dispatch` takes `dry-run`.

```yaml
name: Package prune
on:
  schedule:
    - cron: "23 3 * * *" # daily, off the hour
  workflow_dispatch:
    inputs:
      dry-run:
        type: boolean
        default: true
  workflow_run: # zizmor: ignore[dangerous-triggers] reads and prunes packages only; runs no pull request code
    workflows: ["Build and publish Docker image"]
    types: [completed]
permissions: {}
concurrency:
  group: package-prune
  cancel-in-progress: false
jobs:
  prune:
    if: ${{ github.event_name != 'workflow_run' || (github.event.workflow_run.conclusion == 'success' && github.event.workflow_run.event != 'pull_request') }}
    permissions:
      contents: read
      packages: write
      id-token: write
    uses: ecleangg/.github/.github/workflows/package-prune.yml@<sha> # <ref>
    with:
      packages: container:booky
      dry-run: ${{ !((github.event_name == 'workflow_dispatch' && inputs.dry-run != true) || (github.event_name != 'workflow_dispatch' && vars.PACKAGE_PRUNE_LIVE == 'true')) }}
```

#### pr-comments

`pr-comments.yml`: posts the pull request comments that CI runs prepared, as eclean-ci[bot]. A pull
request run cannot read the app's key (OpenBao issues it only to runs from the default branch), so it
uploads each comment as an artifact `pr-comment-<header>` with the file `body.md` (the coverage
summary action does: `pr-comment-coverage-<name>`). A `workflow_run` workflow in the repo, which always
runs the default branch's code, calls this one after the CI run completed. It acts only when the run was
a `pull_request`, takes the pull request number from the event (runs without one, such as fork pull
requests, are skipped), downloads the `pr-comment-*` artifacts of that run, and creates or updates one
sticky comment per artifact keyed by the name after `pr-comment-`. Artifacts are untrusted text: only
regular `body.md` files of at most 60000 bytes are posted, and never interpolated into a command.
Without the repo's OpenBao role the comment is posted with the workflow token and the job summary says so.
Permissions: `actions: read`, `id-token: write`, `pull-requests: write` (the last only for that fallback).

```yaml
on:
  workflow_run: # zizmor: ignore[dangerous-triggers] relays artifacts to comments; runs no pull request code
    workflows: ["CI"] # the `name:` of each workflow that posts comments
    types: [completed]
permissions: {}
jobs:
  comments:
    permissions:
      actions: read
      id-token: write
      pull-requests: write
    uses: ecleangg/.github/.github/workflows/pr-comments.yml@<sha> # <ref>
```

### Composite actions

`uses: ecleangg/.github/.github/actions/<name>@<sha> # <ref>`.

#### actions/setup-go, setup-node, setup-rust, setup-uv

Set up one toolchain from the repository's pin (see [Toolchains and tools](#toolchains-and-tools)):
`setup-go` (`go-version-file`, default `go.mod`), `setup-node` (`node-version-file`, default
`.node-version`; `fallback-version` when the file is missing; `version` for an exact version, used for
the shared workflows' own helper scripts), `setup-rust` (`working-directory` of `rust-toolchain.toml`;
`fallback-toolchain`; bootstraps rustup from `rustup-version`), `setup-uv` (`version`,
`working-directory`). On self-hosted runners each install runs under `actions/tool-lock`.

#### actions/install-tool

A pinned release binary, checksum-verified, in the runner's tool cache and on `PATH`. Inputs: `name`,
`version`, `url-amd64`, `sha256-amd64`, `url-arm64`, `sha256-arm64`, `binary` (path inside the archive),
`archive` (`tar.gz`, `tar.xz`, `zip`, `none`). A hit costs about a second.

#### actions/tool-lock

`mode: acquire|release` with a `name` (one lock per tool version): a `flock` held by a background
process, for installs into the shared tool cache (`done-marker`: a path that exists once the install is
complete, which skips the lock). Does nothing on GitHub-hosted runners. The setup actions use its script
directly; use the action in a workflow around any other install into the tool cache.

#### actions/changed-files

Lists the files a pull request changes and decides when everything must run. Needs a checkout with
history (the base commit is fetched with `token`). Puts `ci-scope`, `ci-go-packages` and
`ci-rust-packages` on `PATH` and sets `CI_CHANGES_FULL`, `CI_CHANGES_BASE` and `CI_CHANGES_FILES`.

| Input | Default | Meaning |
| --- | --- | --- |
| `full-patterns` | empty | Extra globs; a pull request touching one runs everything |
| `default-full-patterns` | `true` | Also use the built-in list of lockfiles, toolchain pins and tool configuration |
| `filters` | empty | `name: glob !glob` lines; each becomes a key of `matches` |
| `token` | `github.token` | Token to fetch the base commit with |
| `max-files` | `400` | More changed files than this runs everything |
| `push-diff` | `true` | On a push, check the files changed since `github.event.before` (not on forced pushes or new branches) |

| Output | Meaning |
| --- | --- |
| `full` | `true` when everything should be checked |
| `reason` | Why `full` is true, or `changed files` |
| `base` | Commit the changes are relative to (empty when full) |
| `files-file` | File listing the changed, non-deleted paths |
| `count` | Number of changed, non-deleted paths |
| `matches` | JSON object, one boolean per filter name (all true when full) |

Helpers on `PATH` after the action ran:

| Command | Does |
| --- | --- |
| `ci-scope [--ext 'ts\|tsx'] [--glob g] [--dir d] [--full cmd] [--no-files] -- cmd args` | Full run: `--full` (or `cmd args`). Pull request: `cmd args <changed files matching --ext/--glob>`; skips when none match. `--no-files` runs `cmd args` once for tools that find related work from `CI_CHANGES_BASE` |
| `ci-rust-packages` | `--workspace`, or `-p name` for each changed workspace member and every member depending on one; empty when none changed |
| `ci-go-packages` | `./...`, or the changed packages plus every package importing them; empty when none changed |

Permissions: `contents: read`.

```yaml
- uses: actions/checkout@<sha> # <ref>
  with:
    fetch-depth: 0
    persist-credentials: false
- id: changed
  uses: ecleangg/.github/.github/actions/changed-files@<sha> # <ref>
  with:
    filters: |
      code: * !*.md
- if: fromJSON(steps.changed.outputs.matches).code
  run: ci-scope --ext sh -- shellcheck
```

#### actions/host-slot

Queues for one of N slots of a class (default `heavy`) on the runner's host. The slots are file locks
under `$CI_LOCAL_CACHE/slots/<class>` (the one directory every runner of a host can write), held by a
small background process that the runner kills at the end of the job, so a crashed or canceled job frees
its slot. Linux uses `flock`, Windows an exclusive file handle. Without `CI_LOCAL_CACHE` or `flock` it does
nothing, so it is safe on GitHub-hosted runners. Waiting is not FIFO (a waiter retries every 2 to 4 s).
`actions/host-slot/release` hands the slot back before the job's last steps.

| Input | Default | Meaning |
| --- | --- | --- |
| `class` | `heavy` | Slot class; each is counted separately |
| `slots-linux`, `slots-windows` | `3`, `2` | Slots per host; pass `vars.CI_HEAVY_SLOTS_LINUX` and `vars.CI_HEAVY_SLOTS_WINDOWS`; `0` is no limit |
| `wait-minutes` | `90` | Queue time; `0` tries once |
| `on-timeout` | `proceed` | `proceed` warns and runs without a slot; `fail` fails the step |
| `hold-minutes` | `240` | Longest a slot is held if the job's cleanup never kills the holder |
| `directory` | `$CI_LOCAL_CACHE/slots` | Where the locks live |

Outputs: `acquired` (`true` or `false`), `slot`. The wait counts against the job's `timeout-minutes`.

#### actions/local-cache

Two actions, `local-cache/restore` and `local-cache/save`. They keep a cache on the self-hosted
runner's disk (`CI_LOCAL_CACHE`) with no network transfer, and use `actions/cache` where the
variable is not set. Save never overwrites an existing key. Layout and eviction: see [Caching](#caching).

| Input | Default | Meaning |
| --- | --- | --- |
| `path` | required | Newline-separated paths or globs, relative to `working-directory` |
| `key` | required | Exact key |
| `working-directory` | `github.workspace` | Directory the paths are relative to |
| `backend` | `auto` | `auto`, `local` or `remote`; `local` fails when the disk cache is not available |
| `restore-keys` | empty | Restore only: key prefixes tried in order on a miss |
| `scope` | `ref` | `ref`, or `shared`: one scope every ref reads and writes, for keys that pin their content (a tree hash) |
| `lookup-only` | `false` | Restore only: report `cache-hit` and `matched-key` without extracting |

Restore outputs: `cache-hit` (exact match), `matched-key`, `backend` (`local` or `remote`). Save has no
outputs. Permissions: none.

```yaml
- id: cache
  uses: ecleangg/.github/.github/actions/local-cache/restore@<sha> # <ref>
  with:
    path: .svelte-kit
    key: svelte-${{ hashFiles('bun.lock') }}
- if: steps.cache.outputs.cache-hit != 'true' && github.ref_name == github.event.repository.default_branch
  uses: ecleangg/.github/.github/actions/local-cache/save@<sha> # <ref>
  with:
    path: .svelte-kit
    key: svelte-${{ hashFiles('bun.lock') }}
```

#### actions/test-results

Remembers that a job's checks passed on a git tree (see [Test results](#test-results)). `mode: lookup`
before the checks sets `hit` (and `run-url`); `mode: record` after they passed stores the result.
`kind` names the job, `variant` is everything besides the tree that decides the outcome, `path` the
directory whose tree counts (default the whole repository). Only on runners with `CI_LOCAL_CACHE`;
elsewhere a lookup misses and a record does nothing.

```yaml
- id: results
  uses: ecleangg/.github/.github/actions/test-results@<sha> # <ref>
  with:
    mode: lookup
    kind: e2e
- if: steps.results.outputs.hit != 'true'
  run: bunx playwright test
- if: success() && steps.results.outputs.hit != 'true'
  uses: ecleangg/.github/.github/actions/test-results@<sha> # <ref>
  with:
    mode: record
    kind: e2e
```

#### actions/postgres

Starts a throwaway Postgres container on a free local port and waits until it accepts connections.
Needs Docker. A composite action has no post step: `docker rm -f` the `container` output in an
`if: always()` step, or let the ephemeral runner clean up.

| Input | Default | Meaning |
| --- | --- | --- |
| `image` | `postgres:18` | Image, pinned by tag or digest |
| `database` | `test` | Database to create |
| `user` | `postgres` | Superuser name |
| `password` | `postgres` | Superuser password (throwaway) |

Outputs: `url` (`postgres://` URL), `port`, `container`. Permissions: none.

```yaml
- id: pg
  uses: ecleangg/.github/.github/actions/postgres@<sha> # <ref>
- run: cargo test
  env:
    DATABASE_URL: ${{ steps.pg.outputs.url }}
```

#### actions/coverage-summary

Writes a coverage report to the job summary and, on pull requests, a sticky comment (one per `name`):
total line and branch coverage, the delta against the latest run on the default branch, the 10
lowest-covered files and a collapsed table of all of them. On a push to the default branch it uploads
the baseline artifact `coverage-<name>`. A missing baseline is stated in the report, never an error.
Go has no branch coverage; its statements are reported as lines.

| Input | Default | Meaning |
| --- | --- | --- |
| `name` | required | Keys the comment header and the artifact |
| `format` | required | `lcov` (`cargo llvm-cov --lcov`, vitest), `go` (`go test -coverprofile`), `vitest-json` (`json-summary`) |
| `file` | required | The coverage file |
| `baseline-artifact` | `coverage-<name>` | Baseline artifact name |
| `fail-on-error` | `false` | Fail when the file cannot be parsed |
| `comment` | `true` | On pull requests, upload the comment body as the artifact `pr-comment-coverage-<name>` for [`pr-comments`](#pr-comments) to post |
| `github-token` | `github.token` | Token for the baseline download |

Outputs: `line-percent`, `branch-percent`, `report-file`. Permissions: `actions: read`. The pull request run
never posts the comment.

```yaml
- uses: ecleangg/.github/.github/actions/coverage-summary@<sha> # <ref>
  with:
    name: api
    format: lcov
    file: coverage/lcov.info
```

#### actions/package-prune

The script behind [`package-prune.yml`](#package-prune) (`prune.js`, with `plan.js`, `pins.js`, `semver.js`
and unit tests in `plan.test.js` over `tests/fixtures/package-prune`). Needs Node 18 or later and git.
Inputs: `packages`, `token`, `pin-token` (required), `dry-run`, `keep-latest`, `max-deletions`,
`min-age-hours`, `pin-repos`, `consumer-repos`, `require-pins`, as in the workflow. Dry run by default.

#### actions/remote-builder

Creates a buildx builder on the CI's shared buildkitd when the runner gave the job `BUILDKIT_ENDPOINT`,
`BUILDKIT_SERVERNAME` and the client pair in `BUILDKIT_CERT_DIR` (infra `docs/runbooks/ci-services.md`), and
the daemon answers within `timeout-seconds` (30). Output `name` is empty otherwise, with a warning when the
daemon was expected, and the caller builds locally. A daemon that dies during a build fails the build.

`docker-build.yml` and `image-publish.yml` use it with `remote-builder: true`. It is opt-in because:

- Layers and `RUN --mount=type=cache` directories are shared by every job of every repository that uses it,
  so a pull request can write what a release build reads.
- The daemon has less CPU and memory than a large runner and serves all builds at once: check a heavy
  build's peak memory before turning it on.

#### actions/sbom

CycloneDX JSON SBOM of a `path` or an `image` (Syft through `anchore/sbom-action`), uploaded as an
artifact and, with `release-tag`, attached to that release.

| Input | Default | Meaning |
| --- | --- | --- |
| `path` | empty | Directory to catalog; this or `image` |
| `image` | empty | Registry reference, or `docker:<ref>` for the local daemon; this or `path` |
| `output-file` | `sbom.cdx.json` | File to write, relative to the workspace |
| `artifact-name` | `sbom` | Uploaded artifact name |
| `upload-artifact` | `true` | Upload the SBOM as an artifact |
| `release-tag` | empty | Attach to the release with this tag (must exist) |
| `github-token` | `github.token` | Token for the release upload |

Output: `sbom-file`. Permissions: `contents: write` only with `release-tag`.

```yaml
- uses: ecleangg/.github/.github/actions/sbom@<sha> # <ref>
  with:
    path: .
```

#### actions/trivy-image

Scans an image (`image`, pulled from its registry) or a `docker save` archive (`tarball`) for fixed
HIGH and CRITICAL vulnerabilities and for secrets, without a Docker daemon. The Trivy binary and the
vulnerability DB are cached on the runner's disk (see [Caching](#caching)). Every `.trivyignore` entry
needs a reason, as a comment on the line above it or after it; an entry without one fails the step.

| Input | Default | Meaning |
| --- | --- | --- |
| `image` | empty | Registry reference; exactly one of `image` and `tarball` |
| `tarball` | empty | Path to a `docker save` or OCI archive |
| `ignore-file` | `.trivyignore` | The baseline: listed findings do not count. A missing file means none |
| `fail` | `true` | `false` reports only (use on `schedule`) |
| `severity` | `HIGH,CRITICAL` | Severities that count |
| `registry-username` | empty | Credentials for a private image (ghcr.io: the actor) |
| `registry-password` | empty | Registry password or token (ghcr.io: a token with `packages: read`) |
| `title` | the image | Summary heading |

Outputs: `findings`, `report-file`. Permissions: `packages: read` for a private ghcr image.

```yaml
- uses: ecleangg/.github/.github/actions/trivy-image@<sha> # <ref>
  with:
    tarball: ${{ runner.temp }}/image.tar
```

## Baselines and suppressions

Every suppression says why. A suppression without a reason is a finding in review.

| Tool | Where | How |
| --- | --- | --- |
| Trivy (image and Dockerfile) | `.trivyignore` at the repo root (or `path`) | One ID per line, a comment above it with the reason. The file is the baseline for images |
| zizmor | `config/zizmor.yml` in ecleangg/.github for what applies org-wide; `# zizmor: ignore[rule] reason` on the line, or `rules:` in the repo's `.github/zizmor.yml` for the rest | Layered by `central-config` |
| actionlint | `config/actionlint.yaml` in ecleangg/.github; a repo adds only file-specific `paths:` entries in `.github/actionlint.yaml` | Fix it, or `# shellcheck disable=SCxxxx reason` for a script. Layered by `central-config` |
| Opengrep | `// nosemgrep: <rule-id> reason` on the line | Prefer fixing; the rule id is in the summary table |
| OSV | `osv-scanner.toml` with `[[IgnoredVulns]]`, `id` and `reason` | Read automatically |
| TruffleHog | none | Verified secrets are live: rotate them |

Pull requests are compared with their base, so an old finding never blocks an unrelated change. To see
the whole backlog, run the workflow by hand or wait for the `schedule` run.

## Versioning and pinning

`ecleangg/.github` and `ecleangg/.github-private` publish semver releases, `vX.Y.Z`, through the reusable
[`version`](#version) workflow, and callers pin the release commit (`@<sha> # vX.Y.Z`). Nothing pins
`main` and there is no moving `v1` tag. Any repository can use `version.yml` for its own releases.

How a release happens (GitHub only: the workflow token with `contents: write`, GitHub releases, tags and
immutable releases; no GitHub App, no OpenBao):

1. The pull request is the release gate. Its Conventional Commits title sets the bump: `!` after the
   type or a `BREAKING CHANGE:` footer in the body is major, `feat` minor, `fix`, `perf` and `revert`
   patch, anything else releases nothing.
2. While it is open, the workflow keeps one draft release, `Preview: PR #<n>`, for the version the pull
   request would produce, and deletes it when the title releases nothing or the pull request closes. It
   is a preview: concurrent pull requests may show the same number.
3. On merge to the default branch the workflow computes the version again from the latest tag and the
   squash commit's message (title and body), creates the tag on that commit and publishes the release
   with generated notes. Pushes are processed one at a time, so concurrent merges get consecutive
   versions. Nothing stays a draft.
4. A tag or release made with the workflow token starts no other workflow. A caller that publishes
   something chains it in the same run on the outputs `released`, `version` and `tag`.
5. Releases are immutable (repository setting, enforced by the org): the tag, its commit and its
   assets can never move or be deleted, so a pin on a release commit is stable.

Version tags come only from a release. A merge to the default branch that is not a release publishes
commit tags only: images get `sha-<short>` and a moving `main`; npm and cargo packages get nothing
(a repo that already relies on main builds may publish a prerelease `0.0.0-sha.<short>`, nobody
else). `X.Y.Z`, `X.Y` and `latest` on an image, and the npm or cargo version, come from the release
only; pull requests publish nothing. Because a release made with the workflow token starts no workflow,
each repo's push-to-main workflow runs `version` first and its publish jobs `need` it:
`released == 'true'` publishes with `version` and `tag`, anything else takes the commit-tag path
(see [`image-publish`](#image-publish), `tags-mode`, and `publish-npm`'s `version` in
`ecleangg/.github-private`). Files that carry a version are stamped from the release version at
build time rather than committed with it.

For several products in one repository (`oci-optimized` images), each product gets its own caller of
`version` with `tag-prefix: <name>/v` and `version:` read from its file: one release per product
changed by a merge, tag `<name>/v<version>-r<revision>`, notes from the pull request; a changed image
whose version and revision did not move makes no release and publishes `sha-` tags only.

The product rules for `ecleangg/.github` and `ecleangg/.github-private`: their reusable workflows and
actions are the product. Any change to one uses `fix:` or `feat:`, and a change callers can see break
(an input renamed, removed or newly required, an output, a permission, a default that changes
behavior) uses `!`. `ci:`, `docs:`, `chore:` and the rest are only for what touches no product file:
the repository's own CI (the self-test, the release and hygiene callers), docs, templates. Each repo's
`hygiene.yml` enforces it with `pr-hygiene`'s `product-paths`, so a pull request that changes a product
file with another type fails the title check. Renovate commits there are `fix(deps)` for the same
reason, so each merged dependency update is a patch release.

Renovate (the Mend app, org preset `github>ecleangg/.github`, `default.json`) opens one pull request
per repository named `ecleangg workflows` that moves every `ecleangg/.github` and
`ecleangg/.github-private` pin to the newest release, at any time and without the weekly schedule
or the 3 day release age, and merges it when the checks pass (platform automerge). A major release
is not merged by itself. The `# vX.Y.Z` comment is what Renovate reads: a `# main` comment is never
updated, so a pin with one is wrong.

- Templates in `workflow-templates/` are copied into callers, so they carry release pins too and
  Renovate updates them in this repository.
- Inside this repository nothing pins this repository: its workflows use `$/.github/...`. A reusable
  workflow cannot use `./` for its own actions, because there it is the caller's checkout.
- `.github-private` may call `.github` releases; `.github` never uses `.github-private` (only the
  templates name its release workflows, and a template is a caller).
- Versions in files (`Cargo.toml`, `package.json`, `tauri.conf.json`): prefer deriving the version
  from the tag at build time (`needs.version.outputs.version`, stamped by the build step: `npm version
  --no-git-tag-version`, `cargo set-version`, a Tauri config override) and keep the committed value a
  placeholder. If a repo must keep the real version committed, the pull request carries the bump and a
  check compares the files with the preview version.
- Moving every pin by hand, for the first move off `# main` or when Renovate is behind:
  `scripts/repin-release.sh v1.0.0 v1.0.0 ../repo-a ../repo-b`. It rewrites the pins and commits nothing.
- Trying an unreleased change from a branch: pin the branch SHA with the branch name as the comment
  (`# ci/my-branch`) in a draft pull request, and re-pin to a release before it merges.

## How the pins stay fresh

The org Renovate preset (`github>ecleangg/.github`) enables `helpers:pinGitHubActionDigests`, so
Renovate rewrites every other `uses:` to a full SHA with a version comment and opens PRs when a new
release appears; the `ecleangg` pins follow the rule in [Versioning and pinning](#versioning-and-pinning).
Org policy rejects a workflow whose action or reusable workflow is not pinned to a full SHA, and only
allows GitHub-owned actions, verified creators and the org allowlist.

The scanner binaries inside `security.yml` and `actions/trivy-image` (actionlint, zizmor, TruffleHog,
OSV-Scanner, Opengrep, Trivy) are downloaded from the vendor release and verified with `sha256sum -c`
against a digest stored in the workflow. Renovate does not move those: bump the version and the digest
together by hand (the digest is `gh api repos/<owner>/<repo>/releases/latest --jq '.assets[] | select(.name == "<asset>") | .digest'`),
and the Semgrep rules commit the same way. The self-test (`selftest.yml`) must be green before merging
such a bump.

## Central config

Linter and scanner settings that apply to every repository live in `config/` of this repository,
one file per tool, each exception with its reason in a comment. See `config/README.md` for the files,
the layering rule and how to add an exception.
