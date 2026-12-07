# Security policy

## Supported versions

Only the latest release receives security fixes.

## Reporting a vulnerability

Please do not open a public issue. Report it privately through [GitHub's private vulnerability reporting](https://github.com/PillowPillow/tea-shot/security/advisories/new) instead, with the steps to reproduce and the impact you see.

You can expect a first answer within a week. Once a fix is released, the advisory is published with credit to you unless you prefer otherwise.

## Who can send commands

Other apps control TeaShot through `teashot://` URLs. Any web page or link can open such a URL, so each URL must carry a token:

- At its first launch, TeaShot writes a random token of 256 bits to `~/Library/Application Support/TeaShot/token`. The file has mode `0600` and its folder `0700`.
- TeaShot refuses every URL that does not carry this token, for every command, `release` and `stop` included. A web page cannot read the file, so it cannot keep the Mac awake, stop a session or drop a lease.
- The `teashot` command reads the token from the file and adds it to each URL.
- Any process that runs as the same user can read the token. The token does not protect against such a process: it could already run `caffeinate` itself.
- `hold`, `start` and `extend` also need automatic listening, which is off by default.
- TeaShot never writes the token to its log.
- To change the token, delete the file and restart TeaShot.

The App Sandbox lets TeaShot read and write `~/Library/Application Support/TeaShot/` and nothing else outside its container.

## Scope

- The TeaShot app.
- `install.sh`, the Homebrew cask (`homebrew/teashot.rb`) and the release workflow that builds the published zip.

To check that a release zip was built by this repository's release workflow, run `gh attestation verify TeaShot.zip --repo PillowPillow/tea-shot --signer-workflow PillowPillow/tea-shot/.github/workflows/release.yml` with the GitHub CLI signed in.
