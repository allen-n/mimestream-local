# Mimestream Local Debugging

## Doctor Fails With Missing Database

Check whether Mimestream moved its database:

```bash
find "$HOME/Library/Containers/com.mimestream.Mimestream" -name 'Mimestream.sqlite' -print
find "$HOME/Library" -maxdepth 5 -iname '*mimestream*' -print
```

## Permission Denied

Run from the same app/process environment as the agent:

```bash
ls -lah "$HOME/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Mimestream.sqlite"
bash scripts/run-python scripts/mimestream_doctor.py --json
```

If Terminal succeeds but an app-launched agent fails, grant Full Disk Access to the app launching the agent.

## Missing Table Or Column

Dump the schema:

```bash
bash scripts/run-python scripts/mimestream_query.py schema-contract
```

Compare the result with `references/schema.md`. Mimestream may have changed its Core Data model.

## Attachment Path Missing

Check:

```bash
bash scripts/run-python scripts/mimestream_query.py downloaded-attachments --limit 20
```

If `downloaded` is `0`, the file is not expected locally. If `downloaded` is `1` but `local_path_exists` is false, the attachment cache path contract may have changed.

## Body Missing

Plain-text bodies are sparse. Prefer `body_text` when present, otherwise sanitize and use `body_html`.

