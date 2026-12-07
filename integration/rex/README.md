# TeaShot for Rex

This integration keeps the Mac awake while a program in a [Rex](https://www.superlogical.com/rex) pane works. It needs no hook per agent and no setting per project. It also covers agents that run inside a sandbox, such as `sbx`, which cannot open `teashot://` URLs themselves.

## How it works

Programs report their state to Rex with the Program Status Protocol, an `OSC 7501` escape sequence in their output: `working`, `blocked`, `idle`, `done` or `error`. Claude Code already sends it. The sequence travels in the program's output, so it reaches Rex even from inside a sandbox.

`teashot-rex.lua` ships inside TeaShot, next to the `teashot` command, with its installer `teashot-integration-rex`. Both follow the [integration contract](../README.md). It is a Rex script that follows these reports for every pane in every session:

| Pane state | TeaShot |
| --- | --- |
| `working` | Holds a lease for the pane, such as `claude-code-01a24fe8482c`, with a TTL of 120 seconds |
| `blocked` (waiting for your permission or answer) | Releases the lease: the Mac can sleep while the agent waits |
| `idle`, `done`, `error`, or the pane closes | Releases the lease |

The lease id starts with the program's name, so TeaShot shows "claude" in the menu and in **Settings > Automation**.

Every 30 seconds, the script scans every pane. The scan renews the leases, catches a report it missed, and releases the lease of a pane that closed while it worked. If the script stops, its leases end by themselves within 120 seconds.

## Install

Prerequisites:

- A TeaShot version that ships `teashot-rex.lua`. The `teashot` command comes from Homebrew, or from `/Applications/TeaShot.app/Contents/Resources/teashot`.
- **Automatic listening** is on in **Settings > Automation**.

Run once:

```sh
teashot integration install rex
```

**Settings > Automation > Rex** shows the same command, with a **Copy** button.

The command adds 2 lines to the end of `~/.config/rex/init.lua`, then reloads the Rex configuration:

```lua
-- TeaShot for Rex (teashot integration uninstall rex removes these two lines)
pcall(dofile, [[/Applications/TeaShot.app/Contents/Resources/teashot-rex.lua]])
```

- The script ships inside TeaShot, so a TeaShot update also updates it. Nothing is copied.
- `pcall` keeps your configuration working if TeaShot moves or is deleted: Rex skips the line.
- Running the command again replaces the 2 lines; it never adds them twice.

From then on, Rex starts the script each time it loads `init.lua`: when Rex starts, and at each `rex config reload`. The script runs as a detached `rex do teashot-rex.lua --all` process. A lock file, `~/Library/Caches/teashot-rex.pid`, keeps one instance at a time.

`teashot integration status rex` prints `not installed`, `installed, running` or `installed, not running`.

If you move TeaShot to another folder, run `teashot integration install rex` again.

## Uninstall

```sh
teashot integration uninstall rex
```

The command removes the 2 lines from `init.lua`, stops the script and reloads the Rex configuration.

## Run it by hand

To try the script without installing it, or to see what it does:

```sh
rex do /Applications/TeaShot.app/Contents/Resources/teashot-rex.lua --all teashot=/bin/echo log=/tmp/teashot-rex.log
```

| Argument | Effect |
| --- | --- |
| `teashot=PATH` | The command to call. `/bin/echo` logs the calls without opening TeaShot. |
| `blocked=hold` | Keeps the lease while a pane is `blocked`. The default is `release`. |
| `log=PATH` | Appends each call and each start to `PATH`. |

The copy that `init.lua` starts takes no argument, so it uses the defaults.

## Limits

- **Rex has no plugin system.** Rex never sends events to `init.lua`. So `init.lua` only starts the script, and the script runs as a separate `rex do` process. TeaShot cannot edit `init.lua` itself, because the App Sandbox forbids it: the `teashot` command does it.
- **No restart.** If the script stops, Rex starts it again only at its next config load. Run `rex config reload` to start it at once.
- **Programs must send OSC 7501.** A program that does not report its state never holds a lease. Claude Code sends it. Codex: unverified.
- **A report in the first instant of a new pane can be missed.** The next scan catches it within 30 seconds, if the program still works.
- **Unverified:**
  - that a detached process started from `init.lua` survives `rex config reload`. The lock prevents duplicates either way;
  - that Claude Code inside `sbx` sends OSC 7501 to the host terminal.
