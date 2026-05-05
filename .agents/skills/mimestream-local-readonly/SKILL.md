---
name: mimestream-local-readonly
description: Use this skill when the user wants to search, read, summarize, inspect, export, debug, or list attachments from local Mimestream email data on macOS. Use it even if the user only says "my email", "Mimestream", "local mail database", or "email attachments". This skill is read-only and must never modify Mimestream's SQLite database, WAL files, cache directories, or attachments.
compatibility: macOS with local Mimestream data. Scripts prefer uv and fall back to python3 for dependency-free commands.
---

# Mimestream Local Read-Only

Use the bundled scripts for all local Mimestream database access. Do not hand-write SQLite commands unless you are debugging the scripts or schema drift.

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

Run Python scripts through the bundled runner. It uses `uv` if installed, otherwise `python3`, otherwise fails clearly.

```bash
bash scripts/run-python scripts/mimestream_doctor.py --json
```

## Workflow

1. First run in a session:

   ```bash
   bash scripts/run-python scripts/mimestream_doctor.py --json
   ```

2. If doctor fails, read `references/debugging.md`.

3. Query through `scripts/mimestream_query.py`:

   ```bash
   bash scripts/run-python scripts/mimestream_query.py recent --limit 20
   bash scripts/run-python scripts/mimestream_query.py search --q "invoice" --limit 20
   bash scripts/run-python scripts/mimestream_query.py message --message-pk 123
   bash scripts/run-python scripts/mimestream_query.py attachments --message-pk 123
   bash scripts/run-python scripts/mimestream_query.py downloaded-attachments --limit 100
   ```

4. When changing SQL or investigating breakage, read `references/schema.md`.

## Available Scripts

- `scripts/run-python`: deterministic launcher; prefers `uv`, falls back to `python3`.
- `scripts/mimestream_doctor.py`: validates paths, read-only SQLite access, required schema, counts, and attachment path contract.
- `scripts/mimestream_query.py`: emits JSON for recent messages, searches, individual messages, downloaded attachments, and schema contract.

## Gotchas

- Mimestream uses Core Data timestamps: add `978307200` to convert to Unix time.
- Attachment files are expected at `Attachments/p<ZATTACHMENT.Z_PK>/<ZATTACHMENT.ZFILENAME>`.
- `ZATTACHMENT.ZDOWNLOADED = 1` is necessary but not sufficient; also check filesystem existence.
- HTML bodies are much more complete than plain-text bodies.
- Missing access from app-launched agents is often macOS Full Disk Access/TCC, not a database problem.
- Counts can change while Mimestream is running.

