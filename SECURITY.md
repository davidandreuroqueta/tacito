# Security policy

## Supported versions

Only the latest published release gets security fixes. If you run from a clone, update to the latest tag first.

## Reporting a vulnerability

Please do not open a public issue for a security problem.

Use GitHub's private reporting: open the repository's **Security** tab and choose **Report a vulnerability**, or go
straight to <https://github.com/davidandreuroqueta/tacito/security/advisories/new>.

Include what you found, the steps to reproduce it, the version (`git describe --tags`) and the macOS version. Do not
attach real meeting content or personal data.

Tácito has a single maintainer working in their free time. There is no guaranteed response time; you can normally
expect a first answer within a week. Once a fix is ready it ships in a new release and the advisory credits you if you
wish.

## Out of scope

- A plugin you approved doing what its code says. Plugins run as your user with no sandbox, so approve only code you
  trust. See [docs/plugins.md](docs/plugins.md).
- Anything that needs an attacker who already has your user account or your unlocked Mac.
