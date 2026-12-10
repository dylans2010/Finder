# Security Policy

## Supported Versions

| Version | Supported |
|---------|-----------|
| Latest release | ✅ Yes |
| Older releases | ❌ No — please update |

Win Finder is under active development. Security fixes are applied to the latest release only.

## Reporting a Vulnerability

If you discover a security vulnerability in Win Finder, **please do not open a public issue.**

Instead, report it privately by:
1. Going to the [Security tab](https://github.com/Skimmenthal13/winfinder/security) of this repository
2. Clicking **"Report a vulnerability"**

Please include:
- A description of the vulnerability
- Steps to reproduce
- Potential impact
- Your suggested fix (optional but appreciated)

You can expect an acknowledgment within 7 days and a resolution or status update within 30 days.

## Scope

Security issues we care about:
- Arbitrary code execution triggered by opening a folder or file
- Extension system abuse (an `action.json` running without the user's approval, or a filename being interpreted as shell syntax)
- Privilege escalation
- Data exfiltration (Win Finder should never send data anywhere)

## Extension trust model

Extensions are JSON manifests containing shell commands that run with the user's permissions. Win Finder never runs a manifest it merely found on disk: each one must be approved in **Settings → Extensions**, approval is bound to a SHA-256 of the manifest, and any change to the file requires approval again. Selected file paths are passed to the shell as arguments, never interpolated into command text. Details are in [docs/architecture.md](docs/architecture.md).

Approving an extension means trusting its commands completely; Win Finder does not sandbox them.

## Privacy

Win Finder collects no data. Its only network activity is the update check performed by [Sparkle](https://sparkle-project.org), which downloads the release feed. If you observe any other network connection, that is a serious bug — please report it immediately.

See the full [Privacy Policy](https://skimmenthal13.github.io/winfinder/privacy-policy.html) and [Terms of Service](https://skimmenthal13.github.io/winfinder/terms-of-service.html).
