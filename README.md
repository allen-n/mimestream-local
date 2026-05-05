# Mimestream Local

Read-only local access to Mimestream email data for AI agents.

This repo provides a small native macOS broker app that reads Mimestream's local SQLite database and attachment cache, then exposes a narrow Unix-socket API for agents. The goal is to let agents answer questions about local email without granting Codex or other agent processes Full Disk Access.

## Architecture

```text
Mimestream DB + attachments
        ^
        | Full Disk Access
        |
Mimestream Local Broker.app
        ^
        | Unix socket JSON API
        |
Codex / agents / skill client
```

Only the broker app needs access to Mimestream's sandboxed data:

```text
~/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Mimestream.sqlite
~/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Attachments
```

Agents talk to:

```text
~/Library/Application Support/mimestream-local/broker.sock
```

## What It Can Do

The v1 broker supports:

- `help`: describe the broker transport, safety model, and method list
- `methods`: return machine-readable API documentation
- `version`: show broker app and protocol version
- `doctor`: validate DB access, schema, counts, and attachment cache contract
- `accounts`: list connected Mimestream accounts
- `recent`: list recent messages
- `search`: search cached message subject, snippet, sender, and bodies
- `message`: fetch one message by local `message_pk`
- `attachments`: list attachments for one message
- `downloaded_attachments`: list local downloaded attachments
- `copy_attachment`: copy one downloaded attachment by `attachment_pk` into broker export storage
- `schema_contract`: dump schema details useful for debugging Mimestream changes

It does not expose raw SQL, arbitrary file reads, or write access to Mimestream data.

`recent`, `search`, and `downloaded_attachments` can be filtered by account using `--account-pk`, `--account`, or `--address`.

## First Install

Build and install the native broker app plus per-user LaunchAgent:

```bash
cd /Users/allennikka/Developer/mimestream-local/native-broker
bash scripts/install-launch-agent.sh
```

This installs:

```text
~/Applications/Mimestream Local Broker.app
~/Library/LaunchAgents/com.allennikka.mimestream-local-broker.plist
```

Then grant Full Disk Access to:

```text
~/Applications/Mimestream Local Broker.app
```

Do not grant Codex Full Disk Access for normal use.

## Updating After Code Changes

After changing broker code, rebuild, reinstall, restart, and verify with:

```bash
cd /Users/allennikka/Developer/mimestream-local/native-broker
bash scripts/update-app.sh
```

The update script stops the existing LaunchAgent, rebuilds and ad-hoc signs the app bundle, reinstalls the LaunchAgent, waits for the socket, and runs broker `doctor`.

If the update fails, inspect:

```bash
cd /Users/allennikka/Developer/mimestream-local/native-broker
bash scripts/status-launch-agent.sh
ls -lah ~/Library/Logs/mimestream-local/
```

To roll back, check out the desired git commit and rerun:

```bash
cd /Users/allennikka/Developer/mimestream-local/native-broker
bash scripts/update-app.sh
```

## Usage

Use the skill client:

```bash
cd /Users/allennikka/Developer/mimestream-local/.agents/skills/mimestream-local-readonly
bash scripts/run-python scripts/mimestream_broker_client.py version
bash scripts/run-python scripts/mimestream_broker_client.py help
bash scripts/run-python scripts/mimestream_broker_client.py methods
bash scripts/run-python scripts/mimestream_broker_client.py doctor
bash scripts/run-python scripts/mimestream_broker_client.py accounts
bash scripts/run-python scripts/mimestream_broker_client.py recent --limit 20
bash scripts/run-python scripts/mimestream_broker_client.py recent --account Bluestone --limit 20
bash scripts/run-python scripts/mimestream_broker_client.py search --q invoice --limit 20
bash scripts/run-python scripts/mimestream_broker_client.py search --account "Cenva Labs" --q invoice --limit 20
bash scripts/run-python scripts/mimestream_broker_client.py message --message-pk 123
bash scripts/run-python scripts/mimestream_broker_client.py attachments --message-pk 123
bash scripts/run-python scripts/mimestream_broker_client.py downloaded-attachments --limit 100
bash scripts/run-python scripts/mimestream_broker_client.py copy-attachment --attachment-pk 123
```

`copy-attachment` writes to:

```text
~/Library/Application Support/mimestream-local/exports/
```

## LaunchAgent Operations

Check status:

```bash
cd /Users/allennikka/Developer/mimestream-local/native-broker
bash scripts/status-launch-agent.sh
```

Uninstall the LaunchAgent:

```bash
cd /Users/allennikka/Developer/mimestream-local/native-broker
bash scripts/uninstall-launch-agent.sh
```

Logs are written to:

```text
~/Library/Logs/mimestream-local/
```

## Agent Skill

The agent skill lives at:

```text
.agents/skills/mimestream-local-readonly/
```

The skill defaults to the broker client and should be considered the only normal agent interface. Direct SQLite tools are kept outside the skill tree for broker development/debugging:

```text
dev-tools/direct-db/
```

Those direct tools require the calling process to have filesystem permission to the Mimestream container. They are not the default path for agents.

## Safety Model

The broker enforces:

- read-only SQLite connections
- no raw SQL endpoint
- no arbitrary path endpoint
- bounded query limits, default `20`, max `100`
- attachment access only by database `attachment_pk`
- attachment copy only into broker-owned export storage
- Unix socket local transport

The socket is created at mode `0600`.

## Development

Run Python client and direct-tool tests:

```bash
python3 -m unittest tests/test_mimestream_scripts.py
```

Run Swift broker tests:

```bash
cd native-broker
swift test
```

Build the app bundle without installing:

```bash
cd native-broker
bash scripts/build-app.sh
```

## Notes

Mimestream stores message data in a Core Data SQLite schema. Important details are documented in:

```text
MIMESTREAM_LOCAL_FINDINGS.md
.agents/skills/mimestream-local-readonly/references/schema.md
```

Core Data timestamps are seconds since 2001-01-01 UTC. Add `978307200` to convert to Unix time.
