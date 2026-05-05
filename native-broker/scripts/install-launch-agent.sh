#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LABEL="com.allennikka.mimestream-local-broker"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs/mimestream-local" "$HOME/Library/Application Support/mimestream-local/exports"
launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true

"$ROOT/scripts/build-app.sh"
sed "s#__HOME__#$HOME#g" "$ROOT/launchd/$LABEL.plist" > "$PLIST"

launchctl bootstrap "gui/$(id -u)" "$PLIST"
launchctl kickstart -k "gui/$(id -u)/$LABEL"

echo "Installed and started $LABEL"
echo "Socket: $HOME/Library/Application Support/mimestream-local/broker.sock"
echo "Logs: $HOME/Library/Logs/mimestream-local/"
echo "If broker doctor fails with a permissions error, grant Full Disk Access to $HOME/Applications/Mimestream Local Broker.app"
