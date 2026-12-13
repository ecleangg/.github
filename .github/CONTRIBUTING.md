# Contributing to eclean

How we propose, review, and merge changes across eclean repositories.

## Who can contribute

eclean team members and invited collaborators work in these repositories. GitHub Issues and pull requests are limited to them, and private repositories cannot be forked. If you'd like to contribute and aren't on the team, email [community@eclean.gg](mailto:community@eclean.gg) first. To report a bug or suggest a feature without contributing code, see [SUPPORT.md](SUPPORT.md).

## Quick start

- Branch from `main` using a descriptive name like `feat/auth` or `fix/login-bug`.
- Follow the repo's `README.md` to install dependencies and set up your environment.
- Keep each branch focused on one change.

## Issues and planning

We track bugs, proposals, and tasks as GitHub Issues in each repository and roll them up in [organization Projects](https://github.com/orgs/ecleangg/projects).

Every repository shares the same labels:

- `needs-triage`: new issues awaiting review
- `needs-info`: waiting on details from the reporter
- `ready-for-agent`: fully specified for a coding agent
- `ready-for-human`: requires a person

For bug reports, include a short title, steps to reproduce, expected vs. actual behavior, environment details, and logs. For proposals, describe the problem, the proposed solution, and who benefits.

## Pull requests

- Link the related issue in the description (for example, `Fixes #123`).
- Write a clear title and explain what changed and why. We squash-merge, so the PR title and description become the commit message.
- Keep PRs small and focused; split large changes when possible.
- Run the repo's `verify` command before opening a PR (for example, `bun run verify`; see the repo `README.md`) and add or update tests for new behavior.
- Address review feedback, keep the branch current with `main`, and resolve all conversations before merging.

## Commit and PR titles

We follow [Conventional Commits](https://www.conventionalcommits.org/):

```text
type(scope): short description
```

Common types: `feat`, `fix`, `docs`, `style`, `refactor`, `test`, `chore`.

Commits to public repositories must be signed.

## Dependency updates

[Renovate](https://docs.renovatebot.com/) opens dependency update PRs. Non-major updates are grouped into one PR per repository early Monday mornings; major updates and security fixes get their own PRs. Review them like any other change.

---

_For repo-specific setup instructions, see that repository's `README.md`._
