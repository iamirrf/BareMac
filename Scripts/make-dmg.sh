#!/usr/bin/env bash
# Packs dist/BareMac.app into dist/BareMac-<version>.dmg with a drag-to-Applications layout.
#
#   Scripts/make-dmg.sh [path/to/BareMac.app]
set -euo pipefail

cd "$(dirname "$0")/.."
APP="${1:-dist/BareMac.app}"
VERSION="$(tr -d '[:space:]' < VERSION)"
OUT="$(dirname "$APP")/BareMac-$VERSION.dmg"

[[ -d "$APP" ]] || { echo "No app at $APP. Run Scripts/build-app.sh first." >&2; exit 1; }

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f "$OUT"
hdiutil create -volname "BareMac $VERSION" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$OUT" >/dev/null
hdiutil verify "$OUT" >/dev/null
echo "==> $OUT ($(du -h "$OUT" | cut -f1))"
