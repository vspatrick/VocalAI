#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
swift build -c "$CONFIG"

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
EXE="$BIN_DIR/VocalAI"
if [[ ! -x "$EXE" ]]; then
	echo "error: exécutable introuvable : $EXE" >&2
	exit 1
fi

APP="$ROOT/dist/VocalAI.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$EXE" "$APP/Contents/MacOS/VocalAI"
chmod +x "$APP/Contents/MacOS/VocalAI"
strip -x "$APP/Contents/MacOS/VocalAI" 2>/dev/null || true
cp "$ROOT/Packaging/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Packaging/kokoro_server.py" "$APP/Contents/Resources/kokoro_server.py"

# Icon (optional): Packaging/vocalai-icon.png, 1024x1024.
ICON_SRC="$ROOT/Packaging/vocalai-icon.png"
if [[ -f "$ICON_SRC" ]]; then
	ICONSET="$ROOT/dist/.VocalAI.iconset"
	MASTER="$ROOT/dist/.icon_master_1024.png"
	rm -rf "$ICONSET"
	rm -f "$MASTER"
	mkdir -p "$ICONSET"
	sips -s format png "$ICON_SRC" --out "$MASTER" >/dev/null
	sips -z 16 16 "$MASTER" --out "$ICONSET/icon_16x16.png" >/dev/null
	sips -z 32 32 "$MASTER" --out "$ICONSET/icon_16x16@2x.png" >/dev/null
	sips -z 32 32 "$MASTER" --out "$ICONSET/icon_32x32.png" >/dev/null
	sips -z 64 64 "$MASTER" --out "$ICONSET/icon_32x32@2x.png" >/dev/null
	sips -z 128 128 "$MASTER" --out "$ICONSET/icon_128x128.png" >/dev/null
	sips -z 256 256 "$MASTER" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
	sips -z 256 256 "$MASTER" --out "$ICONSET/icon_256x256.png" >/dev/null
	sips -z 512 512 "$MASTER" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
	sips -z 512 512 "$MASTER" --out "$ICONSET/icon_512x512.png" >/dev/null
	sips -z 1024 1024 "$MASTER" --out "$ICONSET/icon_512x512@2x.png" >/dev/null
	iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
	rm -rf "$ICONSET" "$MASTER"
fi

# Signing: a stable identity keeps the Screen Recording and Accessibility
# grants across rebuilds. Ad-hoc (`-`) changes the cdhash every build and
# makes macOS ask again, so prefer a self-signed identity:
#   Security > Assistant de certification > Créer un certificat…
#   Nom : VocalAI Dev — Type : Signature de code
# then: export VOCALAI_SIGN_ID="VocalAI Dev"
SIGN_ID="${VOCALAI_SIGN_ID:-}"
if [[ -z "$SIGN_ID" ]]; then
	if security find-certificate -c "VocalAI Dev" >/dev/null 2>&1; then
		SIGN_ID="VocalAI Dev"
	else
		SIGN_ID="-"
	fi
fi
if [[ "$SIGN_ID" == "-" ]]; then
	echo "note: signature ad-hoc. Les autorisations seront redemandées à chaque compilation." >&2
	echo "      Définis VOCALAI_SIGN_ID avec une identité stable pour éviter cela." >&2
fi
codesign --force --deep --sign "$SIGN_ID" "$APP" >/dev/null 2>&1 || {
	echo "error: la signature a échoué (identité : $SIGN_ID)" >&2
	exit 1
}

/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f -R "$APP" 2>/dev/null || true
touch "$APP"

echo "Construit : $APP"
