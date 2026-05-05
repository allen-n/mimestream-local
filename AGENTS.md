# Mimestream Local

This repository documents and prototypes safe, read-only agent access to the local Mimestream email cache on Allen's macOS machine.

Primary goals:

- let agents inspect local Mimestream messages and downloaded attachments;
- keep all access read-only;
- make Mimestream schema/path breakage easy to detect;
- evolve from simple bundled skill scripts into a packageable local CLI if the interface stabilizes.

Important local data lives outside this repository:

```text
/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Mimestream.sqlite
/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Attachments
```

Do not copy email bodies or attachments into this repository unless the user explicitly asks for a scoped export.

## Native Broker

The preferred architecture is a native Swift broker app:

```text
Mimestream DB/attachments -> Mimestream Local Broker.app -> Unix socket -> Codex/agents
```

Grant Full Disk Access to:

```text
~/Applications/Mimestream Local Broker.app
```

Do not grant Codex Full Disk Access for normal usage.

Build and install:

```bash
cd /Users/allennikka/Developer/mimestream-local/native-broker
bash scripts/install-launch-agent.sh
```

Update after broker code changes:

```bash
cd /Users/allennikka/Developer/mimestream-local/native-broker
bash scripts/update-app.sh
```

Check status:

```bash
cd /Users/allennikka/Developer/mimestream-local/native-broker
bash scripts/status-launch-agent.sh
```

Stop and remove the LaunchAgent:

```bash
cd /Users/allennikka/Developer/mimestream-local/native-broker
bash scripts/uninstall-launch-agent.sh
```

Broker runtime paths:

```text
~/Library/Application Support/mimestream-local/broker.sock
~/Library/Application Support/mimestream-local/exports/
~/Library/Logs/mimestream-local/
```

## Skill

The v0 skill is:

```text
.agents/skills/mimestream-local-readonly/
```

Agents should use:

```bash
cd /Users/allennikka/Developer/mimestream-local/.agents/skills/mimestream-local-readonly
bash scripts/run-python scripts/mimestream_broker_client.py help
bash scripts/run-python scripts/mimestream_broker_client.py methods
bash scripts/run-python scripts/mimestream_broker_client.py doctor
bash scripts/run-python scripts/mimestream_broker_client.py accounts
bash scripts/run-python scripts/mimestream_broker_client.py recent --limit 20
```

`scripts/run-python` prefers `uv`, falls back to `python3`, and fails if neither is available. Keep core scripts dependency-free so both runners work. If future scripts need third-party packages, use PEP 723 inline script metadata and document whether `uv` is required.

Direct SQLite tools are developer-only and live outside the skill:

```text
dev-tools/direct-db/
```

Do not use those tools for normal agent access; they require direct filesystem permission to the Mimestream container.

## Safety Rules

- Never write to the Mimestream SQLite database or its `-wal`/`-shm` files.
- Never write to the Mimestream attachment cache.
- Open SQLite in read-only URI mode.
- Treat attachments as untrusted.
- Keep query output bounded by default.
- Run tests before claiming script changes are complete.

## Tests

Run:

```bash
python3 -m unittest tests/test_mimestream_scripts.py
cd native-broker && swift test
```

The tests use a temporary fake SQLite database and do not touch real email data.
