---
name: mimestream-local-readonly
description: Use this skill when the user wants to search, read, summarize, inspect, export, debug, or list attachments from local Mimestream email data on macOS. Use it even if the user only says "my email", "Mimestream", "local mail database", or "email attachments". This skill is read-only and must never modify Mimestream's SQLite database, WAL files, cache directories, or attachments.
compatibility: macOS with local Mimestream data. Broker client scripts prefer uv and fall back to python3.
---

# Mimestream Local Read-Only

Use the native Mimestream Local Broker for normal access. Codex/agents should talk to the broker over its Unix socket and should not read the Mimestream database directly.

## Safety Rules

- Treat the Mimestream database and attachment cache as read-only.
- Never write inside `~/Library/Containers/com.mimestream.Mimestream`.
- Never run `vacuum`, `reindex`, migrations, checkpoint commands, or write queries.
- Treat attachments as untrusted files. Do not execute attachments.
- Do not load remote resources from email HTML.
- Keep outputs bounded with `--limit` unless the user explicitly requests a broader export.

## Paths

Default database:

```text
~/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Mimestream.sqlite
```

Default attachment cache:

```text
~/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Attachments
```

## Runner

Run Python client scripts through the bundled runner. It uses `uv` if installed, otherwise `python3`, otherwise fails clearly.

```bash
bash scripts/run-python scripts/mimestream_broker_client.py doctor
```

## Workflow

1. First run in a session:

   ```bash
   bash scripts/run-python scripts/mimestream_broker_client.py doctor
   ```

2. If the broker socket is unavailable, ask the user to install/start the native broker from `/Users/allennikka/Developer/mimestream-local/native-broker`.

3. Query through `scripts/mimestream_broker_client.py`:

   ```bash
   bash scripts/run-python scripts/mimestream_broker_client.py help
   bash scripts/run-python scripts/mimestream_broker_client.py methods
   bash scripts/run-python scripts/mimestream_broker_client.py version
   bash scripts/run-python scripts/mimestream_broker_client.py accounts
   bash scripts/run-python scripts/mimestream_broker_client.py recent --limit 20
   bash scripts/run-python scripts/mimestream_broker_client.py recent --account Bluestone --limit 20
   bash scripts/run-python scripts/mimestream_broker_client.py search --q "invoice" --limit 20
   bash scripts/run-python scripts/mimestream_broker_client.py search --account "Cenva Labs" --q "invoice" --limit 20
   bash scripts/run-python scripts/mimestream_broker_client.py message --message-pk 123
   bash scripts/run-python scripts/mimestream_broker_client.py attachments --message-pk 123
   bash scripts/run-python scripts/mimestream_broker_client.py downloaded-attachments --limit 100
   bash scripts/run-python scripts/mimestream_broker_client.py copy-attachment --attachment-pk 123
   ```

4. Direct SQLite tools live outside this skill at `/Users/allennikka/Developer/mimestream-local/dev-tools/direct-db/`. They require the current process to have filesystem permission to the Mimestream container. Use them only for broker development/debugging, not normal agent access.

5. When changing SQL or investigating breakage, read `references/schema.md`.

## Available Scripts

- `scripts/run-python`: deterministic launcher; prefers `uv`, falls back to `python3`.
- `scripts/mimestream_broker_client.py`: default agent interface; sends JSON requests to the native broker socket.

Developer-only direct database tools are in:

```text
/Users/allennikka/Developer/mimestream-local/dev-tools/direct-db/
```

## Gotchas

- Mimestream uses Core Data timestamps: add `978307200` to convert to Unix time.
- Attachment files are expected at `Attachments/p<ZATTACHMENT.Z_PK>/<ZATTACHMENT.ZFILENAME>`.
- `ZATTACHMENT.ZDOWNLOADED = 1` is necessary but not sufficient; also check filesystem existence.
- HTML bodies are much more complete than plain-text bodies.
- Missing access from app-launched agents is often macOS Full Disk Access/TCC, not a database problem.
- Counts can change while Mimestream is running.
