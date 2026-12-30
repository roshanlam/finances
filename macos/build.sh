#!/bin/bash
# Builds Finances.app: the dashboard in a window, with its own Python inside,
# so nothing has to be installed first.
#
#   ./build.sh                       # -> build/Finances.app and a zip beside it
#   SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" ./build.sh
#
# Without SIGN_IDENTITY the app is signed to run on this Mac only. To give it
# to other people it has to be signed with a Developer ID and notarized; see
# README.md. The app is built for this Mac's processor.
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

ZIP="$HERE/build/Finances-$VERSION-mac-$ARCH.zip"
rm -f "$ZIP" && ditto -c -k --keepParent "$APP" "$ZIP"
echo "built $APP ($(du -sh "$APP" | cut -f1))"
echo "      $ZIP ($(du -sh "$ZIP" | cut -f1))"
