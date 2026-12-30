#!/bin/sh
# Puts finances in your applications menu. Run it from the unpacked folder:
#
#     ./install.sh             # install for this user
#     ./install.sh --remove    # take it out again (your data stays)
#
# The program goes to ~/.local/opt/finances and nothing is installed
# system-wide. Your statements and store are in ~/.local/share/finances.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/.local/opt/finances"
ENTRY="${XDG_DATA_HOME:-$HOME/.local/share}/applications/finances.desktop"

if [ "${1:-}" = "--remove" ]; then
  rm -rf "$DEST" "$ENTRY"
  echo "Removed finances. Your data is still in ${XDG_DATA_HOME:-$HOME/.local/share}/finances."
  exit 0
fi

mkdir -p "$(dirname "$DEST")" "$(dirname "$ENTRY")"
if [ "$HERE" != "$DEST" ]; then
  rm -rf "$DEST"
  cp -R "$HERE" "$DEST"
fi
cat > "$ENTRY" <<ENTRY
[Desktop Entry]
Type=Application
Name=finances
Comment=See where your money goes, from the statements you already have
Exec="$DEST/Finances"
Icon=$DEST/_internal/icon.png
Categories=Office;Finance;
Terminal=false
StartupWMClass=Finances
ENTRY
chmod +x "$ENTRY"
echo "finances is in your applications menu. To start it now: $DEST/Finances"
