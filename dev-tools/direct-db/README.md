# Direct DB Tools

These scripts are developer-only tools for broker debugging and schema investigation. They read the Mimestream SQLite database and attachment cache directly, so the process running them needs filesystem permission to the Mimestream container.

Normal agents should use the native broker through:

```bash
cd /Users/allennikka/Developer/mimestream-local/.agents/skills/mimestream-local-readonly
bash scripts/run-python scripts/mimestream_broker_client.py help
```

Use these direct tools only when developing or debugging the broker:

```bash
python3 dev-tools/direct-db/mimestream_doctor.py --json
python3 dev-tools/direct-db/mimestream_query.py schema-contract
```

Safety rules still apply: never write to the Mimestream database, WAL/SHM files, or attachment cache.
