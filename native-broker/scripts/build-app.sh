#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_PATH="${MIMESTREAM_BROKER_APP_PATH:-$HOME/Applications/Mimestream Local Broker.app}"
CONTENTS="$APP_PATH/Contents"
MACOS="$CONTENTS/MacOS"

cd "$ROOT"
swift build -c release

rm -rf "$APP_PATH"
mkdir -p "$MACOS"
cp "$ROOT/.build/release/mimestream-local-broker" "$MACOS/mimestream-local-broker"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
chmod +x "$MACOS/mimestream-local-broker"
codesign --force --deep --sign - "$APP_PATH"

echo "Built $APP_PATH"
echo "Grant Full Disk Access to this app bundle, not to Codex."
