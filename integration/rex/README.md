# TeaShot for Rex

This integration keeps the Mac awake while a program in a [Rex](https://www.superlogical.com/rex) pane works. It needs no hook per agent and no setting per project. It also covers agents that run inside a sandbox, such as `sbx`, which cannot open `teashot://` URLs themselves.

## How it works

Programs report their state to Rex with the Program Status Protocol, an `OSC 7501` escape sequence in their output: `working`, `blocked`, `idle`, `done` or `error`. Claude Code already sends it. The sequence travels in the program's output, so it reaches Rex even from inside a sandbox.

`teashot-rex.lua` ships inside TeaShot, next to the `teashot` command, with its installer `teashot-integration-rex`. Both follow the [integration contract](../README.md). It is a Rex script that follows these reports for every pane in every session:

| Pane state | TeaShot |
| --- | --- |
| `working` | Holds a lease for the pane, such as `claude-code-01a24fe8482c`, with a TTL of 120 seconds |
| `blocked` (waiting for your permission or answer) | Releases the lease: the Mac can sleep while the agent waits |
| `idle`, `done` or `error` | Releases the lease. With `linger`, keeps it for `linger` seconds, then lets it end |
| The pane closes, or its program exits | Releases the lease |

The lease id starts with the program's name, so TeaShot shows "claude" in the menu and in **Settings > Automation**.

Every 30 seconds, the script scans every pane. The scan renews the leases, catches a report it missed, and releases the lease of a pane that closed while it worked. If the script stops, its leases end by themselves within 120 seconds, or within `linger` seconds for a lease it keeps after a pane stops working. The script records these `linger` leases in `~/Library/Caches/teashot-rex.linger`: the next copy takes them over, and `install`, `config` and `uninstall` release them when they stop the script.

## Keep the Mac awake between turns

By default, the lease ends as soon as the program stops working. A `/loop` in Claude Code works in short turns with a pause between them, so the Mac can sleep during each pause.

`linger` keeps the lease for a number of seconds after each turn. Each new turn starts the count again, as a debounce:

```sh
teashot integration config rex linger=600
```

- Choose a `linger` longer than the pause between 2 turns of your loop.
- `linger` applies to every pane, not only to loops: the Mac stays awake `linger` seconds after each turn of any program.
- A `blocked` pane, a pane that closes, or a program that exits still releases its lease at once.

## Settings

| Setting | Values | Default | Effect |
| --- | --- | --- | --- |
| `linger` | `0`, or `10` to `43200` seconds | `0` | Keeps the lease `linger` seconds after a pane stops working. `0` releases it at once. |
| `blocked` | `hold` or `release` | `release` | `hold` keeps the lease while a pane is `blocked`. |

```sh
teashot integration config rex                      # prints the settings
teashot integration config rex linger=600           # changes one setting, keeps the others
teashot integration install rex linger=600          # installs with these settings
```

- The settings live in `~/.config/teashot/rex.conf`, one `KEY=VALUE` per line. The file holds only the values that differ from the defaults.
- `config` restarts the script when the integration is installed, so a change applies at once. The restart releases the leases that `linger` keeps.
- `uninstall` deletes the file.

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
- Running the command again replaces the 2 lines; it never adds them twice. It also stops the running script before Rex starts a new one, and keeps the settings that its own `KEY=VALUE` pairs do not change.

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
| `linger=SECONDS` | Keeps the lease `SECONDS` after a pane stops working. The default is `0`: release at once. |
| `log=PATH` | Appends each call and each start to `PATH`. |

An argument wins over the same setting in `rex.conf`.

The copy that `init.lua` starts takes no argument: it reads its settings from `rex.conf`.

## Limits

- **Rex has no plugin system.** Rex never sends events to `init.lua`. So `init.lua` only starts the script, and the script runs as a separate `rex do` process. TeaShot cannot edit `init.lua` itself, because the App Sandbox forbids it: the `teashot` command does it.
- **No restart.** If the script stops, Rex starts it again only at its next config load. Run `rex config reload` to start it at once.
- **Programs must send OSC 7501.** A program that does not report its state never holds a lease. Claude Code sends it. Codex: unverified.
- **A report in the first instant of a new pane can be missed.** The next scan catches it within 30 seconds, if the program still works.
- **Unverified:**
  - that a detached process started from `init.lua` survives `rex config reload`. The lock prevents duplicates either way;
  - that Claude Code inside `sbx` sends OSC 7501 to the host terminal.
