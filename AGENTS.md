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

## Skill

The v0 skill is:

```text
.agents/skills/mimestream-local-readonly/
```

Agents should use:

```bash
cd /Users/allennikka/Developer/mimestream-local/.agents/skills/mimestream-local-readonly
bash scripts/run-python scripts/mimestream_doctor.py --json
bash scripts/run-python scripts/mimestream_query.py recent --limit 20
```

`scripts/run-python` prefers `uv`, falls back to `python3`, and fails if neither is available. Keep core scripts dependency-free so both runners work. If future scripts need third-party packages, use PEP 723 inline script metadata and document whether `uv` is required.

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
```

The tests use a temporary fake SQLite database and do not touch real email data.

