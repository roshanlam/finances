#!/bin/bash
# Builds Finances.app: the dashboard in a window, with its own Python inside,
# so nothing has to be installed first.
#
#   ./build.sh                       # -> build/Finances.app and a zip beside it
#   SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" ./build.sh
#   APPSTORE=1 ./build.sh            # -> build/AppStore/Finances.app, sandboxed
#
# Without SIGN_IDENTITY the app is signed to run on this Mac only. To give it
# to other people it has to be signed with a Developer ID and notarized, or go
# through the Mac App Store (APPSTORE=1); see README.md. The app is built for
# this Mac's processor.
#
# APPSTORE=1 archives the same app for the App Sandbox and exports it as
# build/AppStore/export/Finances.pkg, signed for the store by Xcode with the
# team in project.yml (Xcode must be signed in to that account).
# APPSTORE=upload also sends it to App Store Connect.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
PYV=3.12
RUNTIME="$HERE/runtime/python"
SITE="$RUNTIME/lib/python$PYV/site-packages"
VERSION="$(sed -n 's/^version = "\(.*\)"/\1/p' "$ROOT/pyproject.toml")"
ARCH="$(uname -m)"

echo "== dashboard"
(cd "$ROOT/web" && { [ -d node_modules ] || npm ci; } && npm run build >/dev/null)
rm -rf "$ROOT/finances/web_dist" && cp -R "$ROOT/web/dist" "$ROOT/finances/web_dist"

echo "== finances $VERSION wheel"
rm -rf "$HERE/build/wheel"
(cd "$ROOT" && uv build --wheel -o "$HERE/build/wheel" >/dev/null)

echo "== python $PYV"
uv python install "$PYV" >/dev/null
PYBIN="$(uv python find --managed-python "$PYV")"
PYROOT="$(cd "$(dirname "$(realpath "$PYBIN")")/.." && pwd)"
rm -rf "$HERE/runtime" && mkdir -p "$RUNTIME"
# Python itself, without what a dashboard never uses: Tk, IDLE, the test
# suite, pip, headers.
rsync -a \
  --exclude 'include' --exclude 'share' --exclude 'lib/pkgconfig' \
  --exclude 'lib/tcl*' --exclude 'lib/tk*' --exclude 'lib/itcl*' --exclude 'lib/thread*' \
  --exclude 'lib/libtcl*' --exclude 'lib/libtk*' \
  --exclude "lib/python$PYV/test" --exclude "lib/python$PYV/tkinter" \
  --exclude "lib/python$PYV/idlelib" --exclude "lib/python$PYV/turtledemo" \
  --exclude "lib/python$PYV/ensurepip" --exclude "lib/python$PYV/config-*" \
  --exclude "lib/python$PYV/site-packages" --exclude '_tkinter*' \
  --exclude '__pycache__' --exclude 'EXTERNALLY-MANAGED' \
  "$PYROOT/" "$RUNTIME/"
# The App Store refuses any app that contains this URL scheme's name, and
# Python lists it among the schemes it knows. Nothing here uses it.
sed -i '' "s/, 'itms-services'\]/]/" "$RUNTIME/lib/python$PYV/urllib/parse.py"
if grep -rq "itms-services" "$RUNTIME/lib/python$PYV/urllib/parse.py"; then
  echo "could not take itms-services out of urllib/parse.py" >&2; exit 1
fi
# One interpreter, and no links for the bundle to carry.
find "$RUNTIME/bin" -mindepth 1 ! -name "python$PYV" -delete
mkdir -p "$SITE"

echo "== finances and what it needs"
uv pip install --quiet --python "$RUNTIME/bin/python$PYV" --target "$SITE" \
  "$HERE"/build/wheel/finances-*.whl
rm -rf "$SITE/bin"
# Compiled once here: the app never writes into its own bundle.
"$RUNTIME/bin/python$PYV" -m compileall -q --invalidation-mode unchecked-hash \
  "$RUNTIME/lib/python$PYV" >/dev/null || true

echo "== app"
(cd "$HERE" && xcodegen --quiet)
xcodebuild -project "$HERE/Finances.xcodeproj" -scheme Finances -configuration Release \
  -derivedDataPath "$HERE/build/dd" -quiet build
APP="$HERE/build/Finances.app"
rm -rf "$APP" && cp -R "$HERE/build/dd/Build/Products/Release/Finances.app" "$APP"

if [ -n "${SIGN_IDENTITY:-}" ]; then
  echo "== signing as $SIGN_IDENTITY"
  # Every program and library inside, then the app around them.
  find "$APP/Contents/Resources/python" -type f \( -name '*.so' -o -name '*.dylib' -o -name "python$PYV" \) \
    -exec codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" {} +
  codesign --force --timestamp --options runtime --entitlements "$HERE/Finances.entitlements" \
    --sign "$SIGN_IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"

if [ -n "${APPSTORE:-}" ]; then
  echo "== Mac App Store build (sandboxed, signed by Xcode for the team in project.yml)"
  STORE="$HERE/build/AppStore"
  rm -rf "$STORE" && mkdir -p "$STORE"
  # The same app, in the App Sandbox. Xcode signs it for development here; the
  # "Sign the Python inside" build step gives the interpreter the sandbox.
  xcodebuild -project "$HERE/Finances.xcodeproj" -scheme Finances -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$STORE/Finances.xcarchive" \
    -derivedDataPath "$HERE/build/dd-store" -allowProvisioningUpdates -quiet \
    FINANCES_APPSTORE=YES CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" \
    CODE_SIGN_ENTITLEMENTS=AppStore.entitlements ENABLE_HARDENED_RUNTIME=YES archive
  echo "archived $STORE/Finances.xcarchive"
  echo "         (its Products/Applications/Finances.app runs on this Mac, in the sandbox)"
  # Signed again for the store, with the profile, as an installer package.
  # APPSTORE=upload sends it to App Store Connect as well.
  DEST=export; [ "$APPSTORE" = "upload" ] && DEST=upload
  TEAM="$(sed -n 's/^ *DEVELOPMENT_TEAM: *//p' "$HERE/project.yml")"
  cat > "$STORE/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$DEST</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>automatic</string>
</dict></plist>
PLIST
  xcodebuild -exportArchive -archivePath "$STORE/Finances.xcarchive" -exportPath "$STORE/export" \
    -exportOptionsPlist "$STORE/export.plist" -allowProvisioningUpdates -quiet
  [ "$DEST" = "export" ] && echo "built    $STORE/export/Finances.pkg"
fi

ZIP="$HERE/build/Finances-$VERSION-mac-$ARCH.zip"
rm -f "$ZIP" && ditto -c -k --keepParent "$APP" "$ZIP"
echo "built $APP ($(du -sh "$APP" | cut -f1))"
echo "      $ZIP ($(du -sh "$ZIP" | cut -f1))"
