# Governance at eclean

This document defines how we make decisions, assign ownership, handle reports, and manage access and licensing across eclean projects.

## Roles and responsibilities

- **Core maintainers:** Set strategy, resolve escalations, and make final decisions when consensus is not reached.
- **Project maintainers:** Run day-to-day operations, review and merge changes under project rules, and escalate governance questions to core maintainers.
- **Community moderators:** Enforce our Code of Conduct and route governance or conduct reports to the right owners.

> [!TIP]
> Check a repository's `README` and `CODEOWNERS` first to find its owners; if it's still unclear, tag a core maintainer.

## Decision making

1. **Consensus:** We work toward consensus through open discussion in issues or RFCs.
2. **RFCs:** Open an RFC for major changes affecting governance, APIs, release policy, or licensing. Include the problem, options, trade-offs, and a recommended path.
3. **Escalation:** If consensus stalls, core maintainers decide, record the decision in the linked PR, issue, or RFC, and share it with the project.

## Reporting

### Where to report

Our repositories do not accept public issues, so send reports directly to the right inbox:

- [community@eclean.gg](mailto:community@eclean.gg): general governance and process questions.
- [legal@eclean.gg](mailto:legal@eclean.gg): legal, CLA, and licensing questions.
- [privacy@eclean.gg](mailto:privacy@eclean.gg): data protection questions.
- [report.eclean.gg](https://report.eclean.gg): confidential reports of corruption, misconduct, or compliance concerns (anonymous if you prefer).
- Team members and collaborators can also open a GitHub Issue in the relevant repository or start an RFC via the [issue template chooser](https://github.com/ecleangg/.github/issues/new/choose).

All inboxes are listed at [eclean.gg/contact](https://eclean.gg/contact).

### What to include

- A short summary of the issue or request.
- Context: repository name, links to PRs or issues, dates, and affected versions.
- Any proposed fix or preferred outcome.

### How we handle reports

- Project maintainers or community moderators acknowledge reports within 3 business days.
- Core maintainers and relevant stakeholders handle confidential email reports.
- Where appropriate, we record decisions and next steps publicly in the linked issue, PR, or RFC.

## Security and incident reporting

Report security issues exclusively through [SECURITY.md](SECURITY.md). Do not post exploit details publicly. Maintainers and security contacts triage reports under our coordinated disclosure process.

## Legal, licensing, and contributor agreements

- Public projects must include a license file. When a project requires a CLA, follow the repository's process and direct legal questions to [legal@eclean.gg](mailto:legal@eclean.gg).
- Respect third-party license terms and call out dependencies with restrictive licenses in RFCs for major architectural changes.

## Access control and protected branches

- Changes to default branches go through pull requests and are squash-merged. Public repositories require signed commits, resolved conversations, and linear history, and block force pushes and branch deletion. Private repositories follow the same workflow where the GitHub plan supports enforcement.
- We grant private repository access and admin permissions on a need-to-work basis and review them regularly.

## Privacy and compliance

We apply privacy-by-design practices and follow applicable data protection laws (such as GDPR and CCPA). Projects that collect or process personal data must document their data flows and controls and consult legal when needed.

## Updating this document

Propose governance changes through an RFC or tracked PR in this repository. Announce significant updates to the organization and link them from the accepting PR.

---

_Unsure where to send a report or what to include? Email [community@eclean.gg](mailto:community@eclean.gg) and we'll route it._
