# Publishing to the App Store

Two apps go to the store: the iOS app in `ios/` (one app for iPhone and iPad)
and the Mac app in `macos/`. This is what is ready in the repository, and what
has to be done by hand in an Apple Developer account.

## What is ready

**iPhone and iPad (`ios/`)**

- One app for both: `TARGETED_DEVICE_FAMILY` is iPhone and iPad, and the iPad
  turns every way, which the store requires.
- **Try it with made-up data** on the first screen. The app is a read-only
  window onto a computer on the home network, which a reviewer does not have.
  This shows every screen working from invented statements carried in the app
  (`ios/Finances/Demo/`), with a banner on each screen saying the numbers are
  made up.
- A privacy manifest (`PrivacyInfo.xcprivacy`): nothing collected, no
  tracking, one stored preference.
- `ITSAppUsesNonExemptEncryption` is false: the app only talks to the user's
  own computer and keeps a key in the Keychain.
- Usage descriptions for the camera (scanning the code) and the local network.
- Screenshots at the sizes the store asks for, from the made-up data:
  `ios/build/screenshots/` (not kept in git). Remake them with the commands at
  the end of this page.

**Mac (`macos/`)**

- `APPSTORE=1 macos/build.sh` builds the app for the App Sandbox, which the Mac
  App Store requires, and exports the signed package. The Python inside runs
  in the app's sandbox. Checked on the archived app: the dashboard starts, the window loads it, and a made-up
  statement is read and reconciled, all inside the sandbox.
- In the sandbox the store and statements live in
  `~/Library/Containers/dev.finances.app/Data/Library/Application Support/finances`.
- Entitlements (`macos/AppStore.entitlements`): the sandbox, network server
  and client (the dashboard, the phone view, Ask), files the user picks, and
  writing to Downloads.
- A privacy manifest, the Finance category, and the App Store's one known
  objection to an embedded Python (a URL scheme name in its standard library)
  taken out at build time.

## What only you can do

1. ~~Join the Apple Developer Program.~~ Done: both projects sign with the
   personal team.
2. ~~Register the App ID.~~ Done: `dev.finances.app`, shared by the iOS and
   Mac apps so one listing covers iPhone, iPad and Mac. (`dev.finances.mac` is
   also in the account from an earlier export and is not used.)
3. ~~Create the app in App Store Connect.~~ Done: one record, "finances:
   Statement Tracker" ("finances" alone was taken), with an iOS and a macOS
   platform, SKU `finances-app`. The name under the icon stays "finances".
4. **A privacy policy URL** is required. It can be a short page that
   says what is true: the apps read your own statements on your own devices,
   collect nothing, and send nothing anywhere unless you ask an AI provider a
   question with your own key.
5. **App Privacy answers**: "Data Not Collected".
6. **Export compliance.** iOS is answered in the app. For the Mac app you are
   asked at upload: it contains standard encryption libraries (OpenSSL through
   Python's `cryptography` package, used to open password-protected PDFs, and
   HTTPS for Ask). That normally falls under the standard exemption, but the
   answer is yours to give.
7. **Review notes.** Say for iOS: "Tap Try it with made-up data at the bottom
   of the first screen to see the app without a computer." Say for the Mac:
   "Drop any bank statement PDF on the window; everything stays on this Mac."
   A reviewer has no statement to hand, so attach a made-up one:
   `uv run python -c "from finances import layout; open('statement.pdf','wb').write(layout.to_pdf(open('tests/fixtures/banks/chase-checking.txt').read()))"`.
8. **Mac screenshots** (1280×800 or 2880×1800) have to be taken by hand from
   the running app.

## Uploading

**iOS**, from `ios/`:

```bash
xcodebuild -project Finances.xcodeproj -scheme Finances -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/Finances.xcarchive \
  -allowProvisioningUpdates archive
xcodebuild -exportArchive -archivePath build/Finances.xcarchive -exportPath build/upload \
  -exportOptionsPlist build/upload.plist -allowProvisioningUpdates
```

`build/upload.plist` holds `method` `app-store-connect`, `destination`
`upload`, the `teamID` and `signingStyle` `automatic`. Product > Archive in
Xcode does the same by hand.

**Mac**: the script does the same through Xcode, and signs the Python inside
on the way:

```bash
APPSTORE=1 macos/build.sh         # -> macos/build/AppStore/export/Finances.pkg
APPSTORE=upload macos/build.sh    # the same, and sends it to App Store Connect
```

Both projects name the team in `project.yml` (`DEVELOPMENT_TEAM`), and Xcode
has to be signed in to that account. Version 0.7.0, build 1 of both has been
uploaded this way.

Raise `CURRENT_PROJECT_VERSION` in the `project.yml` for every upload of the
same version.

## What a reviewer may push back on

- **iOS needs a computer running finances.** The made-up data answers "show us
  it working", but a reviewer can still judge the app too thin without the
  computer side. The Mac app being on the store too helps: say so in the notes.
- **Mac: the window is a web view onto a local server.** That is allowed, but
  it is the part most likely to draw questions.
- **Merchant names in screenshots.** The made-up statements use real company
  names (a streaming service, a grocer). Apple sometimes objects to other
  companies' names in screenshots; crop or retake if it does.
- **A card shows "Overdue" in the made-up data** once its invented due date has
  passed. Remake the data (`scripts/demo_site.py`, then copy the JSON into
  `ios/Finances/Demo/`) before taking final screenshots.

## Remaking the iOS screenshots

```bash
cd ios && xcodegen
xcodebuild -project Finances.xcodeproj -scheme Finances -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO build
# then, for a booted simulator with id $ID and tab 0 to 3:
xcrun simctl install $ID build/dd/Build/Products/Debug-iphonesimulator/Finances.app
xcrun simctl launch $ID dev.finances.app -demo -tab 0
xcrun simctl io $ID screenshot overview.png
```
