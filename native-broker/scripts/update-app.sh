#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$ROOT/.." && pwd)"
SOCKET="$HOME/Library/Application Support/mimestream-local/broker.sock"
CLIENT="$REPO_ROOT/.agents/skills/mimestream-local-readonly/scripts/mimestream_broker_client.py"
RUNNER="$REPO_ROOT/.agents/skills/mimestream-local-readonly/scripts/run-python"
LABEL="com.allennikka.mimestream-local-broker"

"$ROOT/scripts/install-launch-agent.sh"

for _ in {1..50}; do
  if [[ -S "$SOCKET" ]]; then
    break
  fi
  sleep 0.1
done

if [[ ! -S "$SOCKET" ]]; then
  echo "Broker socket did not appear: $SOCKET" >&2
  echo "Check status: $ROOT/scripts/status-launch-agent.sh" >&2
  echo "Check logs: $HOME/Library/Logs/mimestream-local/" >&2
  exit 1
fi

doctor_ok=0
for _ in {1..50}; do
  if bash "$RUNNER" "$CLIENT" doctor >/tmp/mimestream-local-broker-doctor.json 2>/tmp/mimestream-local-broker-doctor.err; then
    doctor_ok=1
    break
  fi
  sleep 0.1
done

if [[ "$doctor_ok" != "1" ]]; then
  echo "Broker started but doctor failed." >&2
  cat /tmp/mimestream-local-broker-doctor.json >&2 2>/dev/null || true
  cat /tmp/mimestream-local-broker-doctor.err >&2 2>/dev/null || true
  echo "Check status: launchctl print gui/$(id -u)/$LABEL" >&2
  echo "Check logs: $HOME/Library/Logs/mimestream-local/" >&2
  echo "If this is a permissions error, grant Full Disk Access to $HOME/Applications/Mimestream Local Broker.app" >&2
  exit 1
fi

cat /tmp/mimestream-local-broker-doctor.json
rm -f /tmp/mimestream-local-broker-doctor.json /tmp/mimestream-local-broker-doctor.err
echo "Broker update verified."
