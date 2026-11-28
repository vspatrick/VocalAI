#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Packaging/Info.plist)"
APP="dist/VocalAI.app"
DMG="dist/VocalAI-${VERSION}.dmg"

# Stable signing identity, same rule as build-app.sh.
SIGN_ID="${VOCALAI_SIGN_ID:-}"
if [[ -z "$SIGN_ID" ]]; then
	if security find-certificate -c "VocalAI Dev" >/dev/null 2>&1; then
		SIGN_ID="VocalAI Dev"
	else
		SIGN_ID="-"
	fi
fi

./build-app.sh "$CONFIG"

echo "→ DMG : $DMG"
rm -f "$DMG"

if command -v create-dmg >/dev/null 2>&1; then
	if create-dmg \
		--volname "VocalAI" \
		--volicon "$APP/Contents/Resources/AppIcon.icns" \
		--background "Packaging/dmg-background.png" \
		--window-pos 200 120 \
		--window-size 600 400 \
		--icon-size 128 \
		--text-size 13 \
		--icon "VocalAI.app" 140 190 \
		--app-drop-link 460 190 \
		--hide-extension "VocalAI.app" \
		--no-internet-enable \
		"$DMG" "$APP"; then
		echo "mise en page : create-dmg"
	else
		echo "note: create-dmg a échoué (autorisation Finder ?), DMG simple à la place." >&2
		rm -f "$DMG"
	fi
fi

# Fallback: plain but correct DMG (app + Applications link).
if [[ ! -f "$DMG" ]]; then
	STAGE="$(mktemp -d)"
	cp -R "$APP" "$STAGE/VocalAI.app"
	ln -s /Applications "$STAGE/Applications"
	hdiutil create -quiet -volname "VocalAI" -srcfolder "$STAGE" -fs HFS+ \
		-format UDRW -ov dist/.tmp.dmg
	hdiutil attach -quiet -nobrowse -mountpoint /Volumes/VocalAI dist/.tmp.dmg
	if [[ -f Packaging/dmg-background.png ]]; then
		mkdir -p /Volumes/VocalAI/.background
		cp Packaging/dmg-background.png /Volumes/VocalAI/.background/background.png
	fi
	hdiutil detach -quiet /Volumes/VocalAI
	hdiutil convert -quiet dist/.tmp.dmg -format UDZO -imagekey zlib-level=9 -o "$DMG"
	rm -f dist/.tmp.dmg
	rm -rf "$STAGE"
fi

# Sign and verify.
if [[ "$SIGN_ID" != "-" ]]; then
	codesign --force --sign "$SIGN_ID" "$DMG" >/dev/null 2>&1 || true
fi
hdiutil verify "$DMG" >/dev/null
echo "→ signé : $SIGN_ID"
echo "→ taille : $(du -h "$DMG" | cut -f1)"
echo "→ sha256 : $(shasum -a 256 "$DMG" | cut -d' ' -f1)"
echo "→ prêt : $DMG"
