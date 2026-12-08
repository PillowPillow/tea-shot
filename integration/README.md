# Integrations

An integration connects TeaShot to another tool, such as a terminal or an agent runner, so that the tool keeps the Mac awake while it works. The `teashot` command has one verb for all of them, so adding an integration never changes the `teashot` contract:

```sh
teashot integration list                 # every integration and its state
teashot integration install NAME [KEY=VALUE...]
teashot integration config NAME [KEY=VALUE...]
teashot integration uninstall NAME
teashot integration status NAME
```

| Integration | Tool | Doc |
| --- | --- | --- |
| `rex` | [Rex](https://www.superlogical.com/rex) | [rex/README.md](rex/README.md) |

## Contract

Each integration is a folder, `integration/NAME/`. `NAME` is made of `a-z`, `0-9` and `-`.

The folder holds:

| File | Role |
| --- | --- |
| `teashot-integration-NAME` | The installer, a POSIX `sh` script. Required. |
| `teashot-NAME…` | The files the integration needs at run time, such as `teashot-rex.lua`. Optional. |
| `README.md` | The doc for users. Required. |

Xcode copies every file of `integration/` into `TeaShot.app/Contents/Resources/`, without the folders, so each file name must be unique: use the `teashot-NAME` prefix. The `README.md` files stay out of the app: add each new one to the exceptions of the `integration` folder in the Xcode project (**TeaShot target > Build Phases**, or `membershipExceptions` in `project.pbxproj`). A second `README.md` in the app makes the build fail.

`teashot integration ACTION NAME [KEY=VALUE...]` runs `sh teashot-integration-NAME ACTION [KEY=VALUE...]`, with `TEASHOT` set to the path of the `teashot` command. Only `install` and `config` take `KEY=VALUE` pairs. The installer must:

- **`install`**: set the integration up, and print one line that says what it did. A second `install` replaces the first one and never duplicates anything. `KEY=VALUE` pairs set settings, as `config` does.
- **`config`**, for an integration with settings: with no pair, print one `KEY=VALUE` line per setting, defaults included. With pairs, check them all, change only those, apply them at once when the integration is installed, then print the settings. A wrong key or value changes nothing and exits with status 2. An integration without settings exits with status 2.
- **`uninstall`**: remove everything `install` and `config` added, and stop what it started. It succeeds when nothing is installed.
- **`status`**: print one short line, such as `not installed` or `installed, running`. `teashot integration list` shows that line.
- Exit with status 0 on success, 1 on failure, and 2 for an unknown action.
- Find its own files from its own folder (`dirname "$0"`), which is `Resources/` in the app.
- Edit a user's configuration file only to add or remove lines it can recognise again, and never rewrite the file when the edit fails.
- Keep the Mac awake only through `teashot`, and only with leases, so that nothing stays awake when the tool or the integration stops. The `teashot` command adds the token that every `teashot://` URL needs.

TeaShot itself cannot install an integration: the App Sandbox forbids it to write outside its container. The `teashot` command does it, as the user.
