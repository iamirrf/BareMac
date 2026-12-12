# Security policy

BareMac is built on a safety contract, and security reports are how that contract stays honest. The full contract lives in [How BareMac stays safe](docs/safety.md).

## What counts as a security issue here

A security issue is any way BareMac could break one of its seven promises, for example:

* Moving or deleting a file in a way that is not Trash only, or emptying the Trash
* Making any network connection, for any reason
* Requiring or using elevated privileges, a helper tool, or files outside the signed in user's own files
* Moving a file that was never shown in a confirmed preview, or moving a path the allowlist should have refused
* Reporting a size that was not measured from the files themselves

Ordinary bugs that do not touch the contract are welcome as regular issues.

## How to report

Please report privately, not in a public issue. Use GitHub private vulnerability reporting from the Security tab of this repository, so the details stay private while the report is reviewed and fixed.

A useful report includes:

* The version of BareMac and the version of macOS
* Which promise is affected and how you found the problem
* The exact steps to reproduce it, with the paths involved if you can share them safely
* What you expected BareMac to do instead

Please do not include other people's private files or data in a report.

## What happens next

Reports are read, reproduced where possible, and fixed with a test that proves the contract holds again. Credit is given in the release notes unless a reporter asks to stay anonymous.

## Supported versions

Fixes land on the latest release. Older releases do not receive separate security patches, so please update before reporting if you can.
