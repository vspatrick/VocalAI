#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

./build-app.sh "${1:-debug}"

# Replace any running copy so the new binary is the one holding the permissions.
pkill -x VocalAI 2>/dev/null || true
sleep 0.3
open "$ROOT/dist/VocalAI.app"
