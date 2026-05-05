#!/usr/bin/env bash
set -euo pipefail

LABEL="com.allennikka.mimestream-local-broker"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
rm -f "$PLIST"
rm -f "$HOME/Library/Application Support/mimestream-local/broker.sock"

echo "Uninstalled $LABEL"
