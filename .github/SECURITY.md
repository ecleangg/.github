# Security Policy

This document explains what to report, where to send it, and how we handle security issues affecting eclean projects.

## What to report

Report anything that could cause information disclosure, data loss, privilege escalation, remote code execution, account takeover, or other security or privacy impact.

> [!IMPORTANT]
> If you're unsure whether something is a security issue, report it anyway and we'll triage it.

## Where to report

Email [security@eclean.gg](mailto:security@eclean.gg) with details. For time-sensitive issues or active production exposure, prefix the subject line with `URGENT`.

Do not open public issues, pull requests, or disclose details publicly before we investigate and coordinate a fix.

To encrypt your report, use our OpenPGP key at [eclean.gg/pgp](https://eclean.gg/pgp). Our [security.txt](https://eclean.gg/.well-known/security.txt) lists the same contact details, and credited researchers appear at [eclean.gg/acknowledgements](https://eclean.gg/acknowledgements).

For public repositories, you can also use GitHub's private vulnerability reporting: open the repository's **Security** tab and select **Report a vulnerability**.

## What to include

More detail speeds up triage and fixes:

- **Summary and scope:** A one-line description of the issue, its impact, and the affected repository, service, or URL.
- **Reproduction:** Exact steps, commands, requests, or a minimal proof of concept, including request/response samples when relevant.
- **Evidence:** Logs, error messages, screenshots, or recordings.
- **Observed vs. expected:** What happened, what you expected, and an estimated severity.
- **Contact and credit:** How to reach you and whether you want public credit, anonymous credit, or no credit.

## Response process and targets

1. **Acknowledgment:** We confirm receipt within 48 hours.
2. **Triage:** We reproduce the issue and assess severity.
3. **Updates:** We keep you posted while working on a fix.
4. **Resolution:** Once fixed, we notify you and coordinate disclosure.

Typical fix targets (complexity can affect timing):

- **Critical:** 7 days
- **High:** 30 days
- **Other:** 90 days

## Coordinated disclosure and safe harbor

Avoid public disclosure until we coordinate a fix. In return, we provide timely acknowledgment and updates, will not pursue legal action for good-faith security research, and will coordinate disclosure timing and credit with you.

### Out of scope

Safe harbor covers good-faith research within these bounds. Do not:

- Use social engineering or phishing against our staff or users.
- Attack our physical premises or hardware.
- Run denial-of-service or volumetric load tests.
- Attack third-party infrastructure we rely on; report issues in those services directly to their owners.
- Access or modify other people's data beyond what is strictly needed to demonstrate the issue. Stop and notify us immediately if you encounter such data.

---

_Thanks for helping keep eclean safe._
