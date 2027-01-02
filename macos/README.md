# finances for the Mac

The dashboard in a window, with nothing to install. The app carries Python and
the finances package; opening it starts the dashboard on this Mac only
(127.0.0.1) and shows it, and quitting stops it.

- **Your data** is in `~/Library/Application Support/finances`: the store
  (`finances.db`), the statements you drop on the dashboard (`PDFs/`), and
  `finances.log`. File > Show Statements in Finder opens it. Deleting the app
  does not delete your data.
- **Nothing leaves the Mac** unless you ask Claude or OpenAI a question on the
  Ask page, exactly as with `finances web`.
- Links to other sites open in your browser. Downloads (the Excel export) go to
  Downloads.

## Building it

Needs Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`), Node and [uv](https://docs.astral.sh/uv/).

```bash
macos/build.sh        # -> macos/build/Finances.app and a zip beside it
```

The script builds the dashboard, puts a trimmed Python 3.12 and the finances
wheel in `macos/runtime/`, and builds the app around them. It builds for the
processor of the Mac it runs on (Apple silicon on an Apple silicon Mac).

To check a build does its job:

```bash
uv run python desktop/smoke.py macos/build/Finances.app/Contents/MacOS/Finances
```

It starts the app on an empty folder and has it read a made-up statement.

## Giving it to other people

A build from `build.sh` is signed to run on the Mac that built it. On any other
Mac, a downloaded copy is stopped by Gatekeeper: the person has to open
System Settings > Privacy & Security and choose Open Anyway, once.

To avoid that, the app has to be signed with a Developer ID certificate (from a
paid Apple Developer account) and notarized:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" macos/build.sh
xcrun notarytool submit macos/build/Finances-*.zip --keychain-profile <profile> --wait
xcrun stapler staple macos/build/Finances.app
```

Signing with a Developer ID has not been tried yet; `Finances.entitlements` is
a starting point for it.

## The Mac App Store

`APPSTORE=1 macos/build.sh` archives the app for the App Sandbox, which the
store requires, and exports a signed package to `build/AppStore/export/`.
`APPSTORE=upload` sends it to App Store Connect as well. Xcode does the
signing, for the team named in `project.yml`. See
[docs/app-store.md](https://github.com/roshanlam/finances/blob/main/docs/app-store.md)
for the rest of the submission.

## How it is put together

| File | What it does |
|---|---|
| `Finances/FinancesApp.swift` | The window, the menus, the starting and failed screens |
| `Finances/Server.swift` | Starts and stops the dashboard, picks the port, keeps the log |
| `Finances/DashboardView.swift` | The web view: links, downloads, file pickers |
| `Finances/launcher.py` | Runs the dashboard, and stops it if the app goes away |
| `project.yml` | The Xcode project is generated from this: `cd macos && xcodegen` |
