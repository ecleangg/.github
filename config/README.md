# Central lint and scan config

Settings and exceptions that apply to every ecleangg repository, in one place. The shared
workflows load them from this directory at the commit of the running workflow, so a caller pinned
to a commit of ecleangg/.github gets the config of that same commit. A caller never copies them.

| Tool | File | Loaded by |
| --- | --- | --- |
| actionlint | `actionlint.yaml` | `security.yml` `workflows` (`-config-file`) |
| zizmor | `zizmor.yml` | `security.yml` `workflows` (`config`) |
| Trivy (severity) | `trivy.yaml` | `security.yml` `trivy-config`, `actions/trivy-image` |
| Opengrep, Trivy (skipped directories) | `scan-excludes.txt` | `security.yml` `opengrep`, `trivy-config` |
| PR title types | `pr-title-types.txt` | `pr-hygiene.yml` |

`.github/actions/central-config` resolves this directory (`github.action_path`, three levels up,
reached with `uses: $/.github/actions/central-config`) and layers a repository's own file on top.

## Layering

actionlint and zizmor read one config file each, so `central-config` writes a merged one:

- actionlint: the repository's `.github/actionlint.yaml` may add `paths:` entries for a glob the
  central file does not use (a file-specific exception). Runner labels and the org-wide patterns
  belong in `actionlint.yaml` here.
- zizmor: the repository's `.github/zizmor.yml` may add `rules:` the central file does not set. A
  single line is better excepted inline: `# zizmor: ignore[rule] reason`.
- Anything the repository sets that the central file sets too is dropped with a `::warning`; the
  central file wins. Other top-level keys are dropped the same way.
- Trivy: the baseline of accepted findings stays per repository in `.trivyignore`, every entry with a
  reason (the scan fails an entry without one). OSV-Scanner (`osv-scanner.toml`) and Opengrep
  (`// nosemgrep: <rule> reason`) exceptions are per finding and none exists in the org today;
  TruffleHog has none (a verified secret is rotated).
- The `exclude` input of `security.yml` adds directories to `scan-excludes.txt`; `types` of
  `pr-hygiene.yml` replaces `pr-title-types.txt`.

## Adding an exception

Put it in the central file when two or more repositories need it, with a comment naming the reason
(and the upstream issue when it is a tool limitation). Keep it local, in the layers above, when it
is about one repository's file. Run the tool with the config locally before opening the pull request:

```
actionlint -config-file config/actionlint.yaml .github/workflows/*.yml
zizmor --config config/zizmor.yml .github
```
