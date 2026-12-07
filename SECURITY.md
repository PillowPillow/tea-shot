# Security policy

## Supported versions

Only the latest release receives security fixes.

## Reporting a vulnerability

Please do not open a public issue. Report it privately through [GitHub's private vulnerability reporting](https://github.com/PillowPillow/tea-shot/security/advisories/new) instead, with the steps to reproduce and the impact you see.

You can expect a first answer within a week. Once a fix is released, the advisory is published with credit to you unless you prefer otherwise.

## Who can send commands

Other apps control TeaShot through `teashot://` URLs. TeaShot checks the sender of each URL:

- Browsers are always refused, so a web page cannot keep the Mac awake or stop a session.
- Any other app needs the human's approval once, given in a notification or in **Settings > Automation**. A refused app can still release leases, which only lets the Mac sleep.
- The `teashot` command and scripts cannot be identified, because the process that sent the URL has already exited. They are accepted while automatic listening is on: turning listening on is their consent. Listening is off by default.
- A URL that launches TeaShot does nothing, because its sender may not be identifiable during the launch.

## Scope

- The TeaShot app.
- `install.sh`, the Homebrew cask (`homebrew/teashot.rb`) and the release workflow that builds the published zip.

To check that a release zip was built by this repository's release workflow, run `gh attestation verify TeaShot.zip --repo PillowPillow/tea-shot --signer-workflow PillowPillow/tea-shot/.github/workflows/release.yml` with the GitHub CLI signed in.
