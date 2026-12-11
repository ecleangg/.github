# Central lint and scan config

Org-wide settings and exceptions for every ecleangg repository live here. Shared workflows load these files at the commit of the running workflow, so a caller pinned to a commit of `ecleangg/.github` gets the matching config automatically. Callers never copy these files.

| Tool | File | Loaded by |
| --- | --- | --- |
| actionlint | `actionlint.yaml` | `security.yml` `workflows` (`-config-file`) |
| zizmor | `zizmor.yml` | `security.yml` `workflows` (`config`) |
| Trivy (severity) | `trivy.yaml` | `security.yml` `trivy-config`, `actions/trivy-image` |
| Opengrep, Trivy (skipped directories) | `scan-excludes.txt` | `security.yml` `opengrep`, `trivy-config` |
| PR title types | `pr-title-types.txt` | `pr-hygiene.yml` |

`.github/actions/central-config` resolves this directory (`github.action_path`, three levels up, invoked via `uses: $/.github/actions/central-config`) and layers a repository's own file on top.

## Layering

`actionlint` and `zizmor` each read a single config file, so `central-config` writes a merged copy:

- **actionlint:** A repo's `.github/actionlint.yaml` can add `paths:` entries for globs the central file doesn't use (file-specific exceptions). Runner labels and org-wide patterns belong in `config/actionlint.yaml` here.
- **zizmor:** A repo's `.github/zizmor.yml` can add `rules:` not set centrally. For single-line exceptions, prefer an inline comment: `# zizmor: ignore[rule] reason`.
- **Conflict resolution:** If a repo sets a key already defined centrally, `central-config` drops the repo's override with a `::warning` and keeps the central value. Unknown top-level keys are dropped the same way.
- **Trivy, OSV, Opengrep, TruffleHog:** Accepted Trivy findings stay per repo in `.trivyignore` with a reason on every entry (entries without a reason fail the scan). OSV-Scanner (`osv-scanner.toml`) and Opengrep (`// nosemgrep: <rule> reason`) exceptions are per finding. TruffleHog has no suppressions: rotate any verified secret.
- **Workflow inputs:** `security.yml`'s `exclude` input appends directories to `scan-excludes.txt`; `pr-hygiene.yml`'s `types` input replaces `pr-title-types.txt`.

## Adding an exception

Add an exception to the central file when two or more repos need it, with a comment explaining why (and the upstream issue if it's a tool limitation). Keep single-repo exceptions in that repo's local config. Test your config locally before opening a PR:

```sh
actionlint -config-file config/actionlint.yaml .github/workflows/*.yml
zizmor --config config/zizmor.yml .github
```
