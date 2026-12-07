# Connect an app to TeaShot

TeaShot can keep the Mac awake on behalf of scripts, AI agents and other apps, for exactly as long as they work. This page explains how automatic listening works and how to connect a client to it.

## Automatic listening

Automatic listening is **off by default**. Turn it on in **Settings > Automation**, or with **Automatic Listening** in the menu (<kbd>⌘L</kbd> while the menu is open). No command can turn it on.

While listening is off:

- TeaShot refuses `hold`, `start` and `extend`.
- `release` and `stop` still work, so a client can let the Mac sleep. [Senders](#senders) lists the exceptions.
- The Automation tab counts the refused requests per app, for example "Refused while listening is off: claude (3), teashot (1)". The count resets when you turn listening on.

Turning listening off drops every active hold at once.

## Senders

TeaShot checks which app sent each URL.

- **The command line.** The `teashot` command, `open`, `osascript` and scripts cannot be identified: the process that sent the URL has already exited. TeaShot accepts them as above; turning listening on is their consent.
- **Browsers.** Every app that can open web pages is refused, for every command, `release` and `stop` included. A web page cannot keep the Mac awake or stop a session.
- **Other apps**, such as Slack, Mail or an Electron app, need your approval once. The first request from an app is refused, and a notification asks "Allow Slack to keep your Mac awake?" with **Allow** and **Don't Allow**. TeaShot asks only while listening is on, and asks once per app until you answer. The app renews its request soon, so the next one goes through once you allow it.
  - An allowed app works like the command line.
  - A refused app cannot `hold`, `start`, `extend` or `stop`. It can always `release`.

The **Apps** list in **Settings > Automation** shows each app with an answer or a question pending, and lets you allow it, refuse it, or forget it. Forgetting an app makes TeaShot ask again. If notifications are off for TeaShot, no question appears: answer in this list instead.

## Leases

Each request to keep the Mac awake is a **lease**: an id and a time to live (TTL).

- The client sends `hold` with an id and a TTL from 10 seconds to 12 hours.
- Another `hold` with the same id renews the lease with the new TTL.
- `release` ends the lease at once.
- A lease that is not renewed ends by itself when its TTL runs out. A client that crashes or forgets to release never keeps the Mac awake for longer than its last TTL.
- Several leases can overlap. The Mac stays awake until the last one ends.
- A lease keeps the Mac awake but lets the screen turn off, so the screen lock still happens while an agent works. It takes the **While TeaShot is active** options in Settings, except **Keep the display on**. A manual session keeps the screen on as before.
- TeaShot keeps at most 32 leases. A hold with a 33rd id is refused; renewing an existing id always works.

The app name is the part of the id before its first dash: `claude-4f2a9c1e` belongs to `claude`. The menu and the Automation tab show leases by app name. An id is 1 to 64 characters among `a-z`, `0-9`, `.`, `_` and `-`.

The **Active holds** list in **Settings > Automation** shows each lease, its app, the time left and a **Release** button. A lease released with this button is refused for 15 minutes, so its client cannot take it back at its next renewal.

## Transport

Every request is a `teashot://` URL. TeaShot has no network listener.

| URL | Effect |
| --- | --- |
| `teashot://hold?id=ID&ttl=SECONDS` | Takes or renews the lease `ID` for `SECONDS` |
| `teashot://release?id=ID` | Ends the lease `ID` |
| `teashot://start?minutes=N` | Starts the manual session for `N` minutes: 30, 60, 120, 240, 480 or 720 |
| `teashot://start` | Starts the manual session for the **Keep Awake** duration, or for 60 minutes if that duration has no limit |
| `teashot://extend` | Adds 30 minutes to a timed manual session |
| `teashot://stop` | Stops the manual session |

A request from another app never starts a session without a limit, and never ends a running session sooner: if the manual session has no limit or ends later, `start` leaves it unchanged. To shorten it, send `stop`, then `start`.

Open the URLs in the background, so TeaShot does not take focus. Opening a `teashot://` URL launches TeaShot if it is not running, but that first URL does nothing: send it again once TeaShot runs. `teashot on` is the only CLI command that launches TeaShot, so run it twice in that case.

```sh
open -g "teashot://hold?id=myapp-job42&ttl=600"
```

From Swift:

```swift
let configuration = NSWorkspace.OpenConfiguration()
configuration.activates = false
NSWorkspace.shared.open(
    URL(string: "teashot://hold?id=myapp-job42&ttl=600")!,
    configuration: configuration)
```

## The `teashot` command

TeaShot ships a POSIX shell wrapper at `TeaShot.app/Contents/Resources/teashot`. The Homebrew cask links it into your `PATH`. Without Homebrew, call it by its full path, `/Applications/TeaShot.app/Contents/Resources/teashot`, or link it yourself.

```sh
teashot hold ID [TTL]       # TTL in seconds, from 10 to 43200, 900 by default
teashot release ID
teashot run -- COMMAND...   # hold a lease while COMMAND runs
teashot integration list    # integrations with other tools, such as rex, and their state
teashot integration install|uninstall NAME
teashot on [MIN]            # start the manual session; MIN is 30, 60, 120, 240, 480 or 720
teashot extend              # add 30 minutes
teashot off                 # stop the manual session
```

- `hold`, `release`, `run`, `extend` and `off` do nothing when TeaShot is not running, so a TeaShot you quit is never relaunched.
- Only `on` launches TeaShot. On a fresh install, listening is off, so the launched TeaShot refuses the start. Turn listening on first.
- A wrong command, `ID`, `TTL` or `MIN` prints the usage on stderr and exits with status 2, without contacting TeaShot.

### Wrap a long command

`teashot run` holds a lease for as long as a command runs:

```sh
teashot run -- make release
teashot run -- ./backup.sh --full
```

- The lease id is the command name followed by the shell's process id, for example `make-48213`.
- The lease has a TTL of 120 seconds and `run` renews it every 60 seconds.
- When the command ends, `run` releases the lease and exits with the command's status. Ctrl-C stops the command and releases the lease at once. A `kill` sent to `run` alone takes effect only when the command ends.
- If TeaShot is not running when the command starts, the command runs without a lease.

## Claude Code

Add these hooks to `~/.claude/settings.json`. Each prompt and each tool call renews a 15-minute lease, and the end of the turn releases it. **Settings > Automation > Claude Code** shows the same snippet, with a **Copy** button.

```json
{
  "hooks": {
    "UserPromptSubmit": [
      { "hooks": [{ "type": "command", "async": true, "command": "teashot hold claude-$(jq -r .session_id) 900" }] }
    ],
    "PreToolUse": [
      { "hooks": [{ "type": "command", "async": true, "command": "teashot hold claude-$(jq -r .session_id) 900" }] }
    ],
    "Stop": [
      { "hooks": [{ "type": "command", "command": "teashot release claude-$(jq -r .session_id)" }] }
    ],
    "StopFailure": [
      { "hooks": [{ "type": "command", "command": "teashot release claude-$(jq -r .session_id)" }] }
    ],
    "SessionEnd": [
      { "hooks": [{ "type": "command", "command": "teashot release claude-$(jq -r .session_id)" }] }
    ]
  }
}
```

Claude Code passes the hook input as JSON on stdin, and `jq -r .session_id` reads the session id from it. Each session gets its own lease, so two sessions in parallel keep the Mac awake until both stop. This needs [`jq`](https://jqlang.org).

The hold hooks run in the background, so they never slow Claude down. Claude Code does not order them against the `Stop` hook: a hold that arrives after the release takes the lease again, and the Mac stays awake up to 15 more minutes.

## Codex

Add these hooks to `~/.codex/hooks.json`. Codex has no `PreToolUse` event, so `PostToolUse` renews the lease.

```json
{
  "hooks": {
    "UserPromptSubmit": [
      { "hooks": [{ "type": "command", "command": "teashot hold codex-$(jq -r .session_id) 1800" }] }
    ],
    "PostToolUse": [
      { "hooks": [{ "type": "command", "command": "teashot hold codex-$(jq -r .session_id) 1800" }] }
    ],
    "Stop": [
      { "hooks": [{ "type": "command", "command": "teashot release codex-$(jq -r .session_id)" }] }
    ],
    "SessionEnd": [
      { "hooks": [{ "type": "command", "command": "teashot release codex-$(jq -r .session_id)" }] }
    ]
  }
}
```

Unverified: these hooks assume that the Codex hook input has a `session_id` field. If it does not, `jq` prints `null` and every session shares the id `codex-null`: the Mac then sleeps as soon as the first session stops.

## Rex

[TeaShot for Rex](../integration/rex/README.md) keeps the Mac awake while any program in a Rex pane reports `working`, with no hook to write. Install it once with `teashot integration install rex`.

## Troubleshooting

- **`teashot: command not found` in a hook.** Hook shells may not have Homebrew's bin directory on their `PATH`. Use the full path to `teashot` and `jq`, such as `/opt/homebrew/bin/teashot`. **Settings > Automation** shows the path of the wrapper inside the app.
- **Nothing happens.** Check that listening is on. While it is off, the Automation tab names the apps whose requests it refused. If the client is an app, check that the **Apps** list allows it.
- **"These holds do not keep the Mac awake".** macOS refused the power assertion. The menu shows the error. The next renewal tries again.
- **To see what TeaShot holds**, run `pmset -g assertions | grep -A1 TeaShot`.

## Limits

- **Sandboxes.** An agent inside a sandbox that cannot open URLs on the host, such as a Docker sandbox, cannot reach TeaShot. Run the hooks on the host: Claude Code hooks already run outside its own sandbox. In [Rex](https://www.superlogical.com/rex), [TeaShot for Rex](../integration/rex/README.md) follows the state that each pane reports, from inside a sandbox too.
- **The lid.** Closing the lid still puts the Mac to sleep, unless it is on AC power with an external display connected.
