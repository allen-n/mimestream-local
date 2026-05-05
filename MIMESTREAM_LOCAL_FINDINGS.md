# Mimestream Local Storage Findings

Date investigated: 2026-05-05  
Machine user: `allennikka`  
Goal: give local AI agents read access to Mimestream email bodies and downloaded attachments, while making schema/path breakage easy to detect and debug.

## Executive Summary

Mimestream keeps its local state in a macOS sandbox container. The useful data for agents is concentrated in one SQLite database and one attachment cache directory:

```text
/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Mimestream.sqlite
/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Attachments
```

The SQLite database contains message metadata, cached message bodies, mailbox/account metadata, and attachment metadata. Downloaded attachment files are stored outside the database under `Attachments/p<ZATTACHMENT.Z_PK>/<ZATTACHMENT.ZFILENAME>`.

Agents should treat this data as read-only. Do not write to the SQLite database or cache directories. Use SQLite read-only mode and ideally copy the database plus `-wal`/`-shm` sidecars to a temporary snapshot before heavier indexing.

## App And Container Locations

Installed application:

```text
/Applications/Mimestream.app
```

Main sandbox container:

```text
/Users/allennikka/Library/Containers/com.mimestream.Mimestream
```

Share extension sandbox container:

```text
/Users/allennikka/Library/Containers/com.mimestream.Mimestream.ShareExtension
```

Group container:

```text
/Users/allennikka/Library/Group Containers/group.com.mimestream.Mimestream
```

The group container was effectively empty for email purposes during this investigation:

```text
/Users/allennikka/Library/Group Containers/group.com.mimestream.Mimestream
/Users/allennikka/Library/Group Containers/group.com.mimestream.Mimestream/Library
/Users/allennikka/Library/Group Containers/group.com.mimestream.Mimestream/Library/Application Support
/Users/allennikka/Library/Group Containers/group.com.mimestream.Mimestream/Library/Preferences
/Users/allennikka/Library/Group Containers/group.com.mimestream.Mimestream/Library/Application Scripts
/Users/allennikka/Library/Group Containers/group.com.mimestream.Mimestream/Library/Caches
```

## Primary Data Directory

Primary Mimestream application support directory:

```text
/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream
```

Observed contents:

```text
.Mimestream_SUPPORT/
Attachments/
License.mimestream-license
Mimestream.sqlite
Mimestream.sqlite-shm
Mimestream.sqlite-wal
Persistence.plist
```

Observed sizes on 2026-05-05:

```text
1.0G  Application Support/Mimestream
673M  Mimestream.sqlite
382M  Attachments
1.4M  Mimestream.sqlite-wal
32K   Mimestream.sqlite-shm
```

The `-wal` and `-shm` files matter because Mimestream appears to keep the database live while running. A read-only agent can query the main DB directly, but snapshotting all three files together is safer for repeatable indexing.

## Secondary Download Directory

Mimestream also uses a Mail-style downloads directory:

```text
/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Mail Downloads
```

Observed subdirectories:

```text
Drafts/
Attachments/
```

Observed size:

```text
688K
```

This directory contained only a handful of files. It looks like an opened/downloaded/draft file location, not the main attachment cache. The main attachment cache is:

```text
/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Attachments
```

## Database Tables

Tables observed in `Mimestream.sqlite`:

```text
ZACCOUNT
ZATTACHMENT
ZCONTACT
ZCONTACTEMAILADDRESS
ZCONTACTGROUP
ZFILTER
ZFORWARDINGADDRESS
ZIDENTITY
ZMAILBOX
ZMESSAGE
ZMESSAGECONTENT
ZMESSAGETHREAD
ZPROFILE
ZSNOOZEDITEM
ZUSERACTION
Z_11USERMAILBOXES
Z_3CONTACTGROUPS
Z_METADATA
Z_MODELCACHE
Z_PRIMARYKEY
```

These table names and `Z*` column names are consistent with Apple Core Data SQLite storage.

## Counts Observed

Counts changed slightly during investigation because Mimestream was live. Latest observed counts:

```text
message_count          18894
content_count          18894
attachment_count       7442
downloaded_attachments 2861
html_body_count        18884
text_body_count        1756
```

Earlier in the same session, counts were:

```text
message_count          18892
content_count          18892
downloaded_attachments 2860
```

This is expected if new mail arrives or attachments are downloaded while inspecting.

Attachment file count under the cache:

```text
3040 files under Application Support/Mimestream/Attachments
```

The file count can exceed downloaded attachment rows because cache layout and duplicate filenames are not a one-to-one logical mail concept.

## Important Tables

### `ZMESSAGE`

Purpose: one row per cached message. Contains message flags, account/thread references, dates, sender header, subject, snippet, and server IDs.

Columns observed:

```text
Z_PK INTEGER PRIMARY KEY
Z_ENT INTEGER
Z_OPT INTEGER
ZCATEGORIZEDFORUMS INTEGER
ZCATEGORIZEDPERSONAL INTEGER
ZCATEGORIZEDPROMOTIONS INTEGER
ZCATEGORIZEDSOCIAL INTEGER
ZCATEGORIZEDUPDATES INTEGER
ZHASATTACHMENT INTEGER
ZHISTORYID INTEGER
ZISDRAFT INTEGER
ZISFLAGGED INTEGER
ZISIMPORTANT INTEGER
ZISININBOX INTEGER
ZISSENT INTEGER
ZISSNOOZED INTEGER
ZISSPAM INTEGER
ZISTEMPORARY INTEGER
ZISTRASHED INTEGER
ZISUNREAD INTEGER
ZSIZEESTIMATE INTEGER
ZACCOUNT INTEGER
ZCONTENT INTEGER
ZSNOOZEDITEM INTEGER
ZTHREAD INTEGER
ZDATERECEIVED TIMESTAMP
ZDATERECEIVEDADJUSTEDFORSNOOZE TIMESTAMP
ZDATESENT TIMESTAMP
ZSNOOZEDDATE TIMESTAMP
ZUNSNOOZEDATE TIMESTAMP
ZFROMHEADER VARCHAR
ZSERVERDRAFTID VARCHAR
ZSERVERID VARCHAR
ZSNIPPET VARCHAR
ZSUBJECT VARCHAR
```

Useful fields:

- `Z_PK`: local Core Data primary key for the message.
- `ZCONTENT`: points to `ZMESSAGECONTENT.Z_PK`.
- `ZACCOUNT`: points to `ZACCOUNT.Z_PK`.
- `ZTHREAD`: points to `ZMESSAGETHREAD.Z_PK`.
- `ZSERVERID`: Gmail/server message identifier.
- `ZFROMHEADER`, `ZSUBJECT`, `ZSNIPPET`: useful lightweight metadata.
- `ZDATERECEIVED`, `ZDATESENT`: Core Data absolute time, not Unix time.

### `ZMESSAGECONTENT`

Purpose: cached message body and full email headers/recipient fields.

Columns observed:

```text
Z_PK INTEGER PRIMARY KEY
Z_ENT INTEGER
Z_OPT INTEGER
ZMESSAGE INTEGER
ZDATESENT TIMESTAMP
ZRESENTDATE TIMESTAMP
ZBCC VARCHAR
ZBODYHTML VARCHAR
ZBODYTEXT VARCHAR
ZCC VARCHAR
ZCOMMENTS VARCHAR
ZINREPLYTO VARCHAR
ZKEYWORDS VARCHAR
ZLISTID VARCHAR
ZLISTUNSUBSCRIBE VARCHAR
ZLISTUNSUBSCRIBEPOST VARCHAR
ZMESSAGEID VARCHAR
ZREFERENCES VARCHAR
ZREPLYTO VARCHAR
ZRESENTBCC VARCHAR
ZRESENTCC VARCHAR
ZRESENTFROM VARCHAR
ZRESENTMSGID VARCHAR
ZRESENTSENDER VARCHAR
ZRESENTTO VARCHAR
ZSENDER VARCHAR
ZTO VARCHAR
```

Useful fields:

- `ZBODYHTML`: HTML body. Present for nearly all cached messages.
- `ZBODYTEXT`: plain-text body. Present for fewer messages.
- `ZTO`, `ZCC`, `ZBCC`, `ZSENDER`, `ZREPLYTO`: recipient/sender header fields.
- `ZMESSAGEID`, `ZINREPLYTO`, `ZREFERENCES`: useful for threading/debugging.

### `ZATTACHMENT`

Purpose: attachment metadata. Local files are not BLOBs in this table; they are separate files in the attachment cache.

Columns observed:

```text
Z_PK INTEGER PRIMARY KEY
Z_ENT INTEGER
Z_OPT INTEGER
ZDOWNLOADED INTEGER
ZINLINE INTEGER
ZSIZE INTEGER
ZCONTENT INTEGER
Z_FOK_CONTENT INTEGER
ZCONTENTID VARCHAR
ZFILENAME VARCHAR
ZMIMETYPE VARCHAR
ZSERVERID VARCHAR
```

Useful fields:

- `Z_PK`: local attachment ID.
- `ZCONTENT`: points to `ZMESSAGECONTENT.Z_PK`.
- `ZDOWNLOADED`: `1` means the attachment should be available locally.
- `ZINLINE`: likely indicates inline image/part vs normal attachment.
- `ZFILENAME`, `ZMIMETYPE`, `ZSIZE`: file metadata.
- `ZSERVERID`: server-side attachment ID.

### `ZACCOUNT`

Purpose: account-level settings and account/profile links. Avoid exposing more than needed to agents.

Selected useful columns:

```text
Z_PK INTEGER PRIMARY KEY
ZPROFILE INTEGER
ZNAME VARCHAR
ZUSERID VARCHAR
ZISDISABLED INTEGER
```

### `ZIDENTITY`

Purpose: email identity records for accounts.

Columns observed:

```text
Z_PK INTEGER PRIMARY KEY
ZALIAS INTEGER
ZDEFAULTFORCOMPOSE INTEGER
ZDEFAULTFORREPLY INTEGER
ZPRIMARY INTEGER
ZACCOUNT INTEGER
ZADDRESS VARCHAR
ZDISPLAYNAME VARCHAR
ZREPLYTOADDRESS VARCHAR
ZSIGNATURE VARCHAR
...
```

This table is likely where account email addresses live. Treat it as sensitive.

### `ZMAILBOX`

Purpose: mailbox/label/folder metadata.

Columns observed:

```text
Z_PK INTEGER PRIMARY KEY
ZISVIRTUAL INTEGER
ZSHOWASTAG INTEGER
ZTOTALMESSAGECOUNT INTEGER
ZTOTALTHREADCOUNT INTEGER
ZUNREADMESSAGECOUNT INTEGER
ZUNREADTHREADCOUNT INTEGER
ZACCOUNT INTEGER
ZROLE VARCHAR
ZSERVERID VARCHAR
ZSHOWINMAILBOXLISTVALUE VARCHAR
ZNAME VARCHAR
ZTAGBACKGROUNDCOLOR VARCHAR
ZTAGTEXTCOLOR VARCHAR
```

## Observed Indexes

Useful indexes present:

```text
ZACCOUNT_ZPROFILE_INDEX on ZACCOUNT(ZPROFILE)
ZATTACHMENT_ZCONTENT_INDEX on ZATTACHMENT(ZCONTENT)
ZMAILBOX_ZACCOUNT_INDEX on ZMAILBOX(ZACCOUNT)
ZMESSAGE_ZACCOUNT_INDEX on ZMESSAGE(ZACCOUNT)
ZMESSAGE_ZCONTENT_INDEX on ZMESSAGE(ZCONTENT)
ZMESSAGE_ZSNOOZEDITEM_INDEX on ZMESSAGE(ZSNOOZEDITEM)
ZMESSAGE_ZTHREAD_INDEX on ZMESSAGE(ZTHREAD)
ZMESSAGECONTENT_ZMESSAGE_INDEX on ZMESSAGECONTENT(ZMESSAGE)
```

The important performance implication: joining `ZMESSAGE -> ZMESSAGECONTENT` and `ZATTACHMENT -> ZMESSAGECONTENT` should be cheap.

## Join Model

The core relationships inferred from schema and spot checks:

```text
ZMESSAGE.ZCONTENT        -> ZMESSAGECONTENT.Z_PK
ZMESSAGECONTENT.ZMESSAGE -> ZMESSAGE.Z_PK
ZATTACHMENT.ZCONTENT     -> ZMESSAGECONTENT.Z_PK
ZMESSAGE.ZACCOUNT        -> ZACCOUNT.Z_PK
ZIDENTITY.ZACCOUNT       -> ZACCOUNT.Z_PK
ZMAILBOX.ZACCOUNT        -> ZACCOUNT.Z_PK
ZMESSAGE.ZTHREAD         -> ZMESSAGETHREAD.Z_PK
```

There are no foreign keys declared in SQLite, so code should verify expected columns and joins explicitly.

## Attachment File Layout

Primary cache:

```text
/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Attachments
```

Observed layout:

```text
Attachments/p<integer>/<filename>
```

The integer appears to match `ZATTACHMENT.Z_PK`.

Example verified:

```text
ZATTACHMENT.Z_PK     = 30773
ZATTACHMENT.ZFILENAME = image630849.png
file path             = Attachments/p30773/image630849.png
```

Full absolute path pattern:

```text
/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Attachments/p<ZATTACHMENT.Z_PK>/<ZATTACHMENT.ZFILENAME>
```

Agents should not assume every `ZATTACHMENT` row has a local file. Check both:

```sql
ZDOWNLOADED = 1
```

and filesystem existence.

## Date Handling

Mimestream/Core Data timestamps use Apple Core Data absolute time: seconds since 2001-01-01 00:00:00 UTC.

Convert to Unix time by adding `978307200`.

SQLite example:

```sql
datetime(m.ZDATERECEIVED + 978307200, 'unixepoch')
```

## Read-Only Access Recipes

Open the DB in SQLite read-only URI mode:

```bash
sqlite3 "file:/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application%20Support/Mimestream/Mimestream.sqlite?mode=ro"
```

Important: spaces must be URL-escaped when using SQLite URI mode.

For Python:

```python
import sqlite3

db_uri = "file:/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application%20Support/Mimestream/Mimestream.sqlite?mode=ro"
conn = sqlite3.connect(db_uri, uri=True)
```

For long-running indexing, prefer a snapshot directory:

```bash
mkdir -p /tmp/mimestream-snapshot
cp "/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Mimestream.sqlite" /tmp/mimestream-snapshot/
cp "/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Mimestream.sqlite-wal" /tmp/mimestream-snapshot/ 2>/dev/null || true
cp "/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Mimestream.sqlite-shm" /tmp/mimestream-snapshot/ 2>/dev/null || true
```

Do not use shell commands that write into the Mimestream container.

## Query Examples

### Recent Messages

```sql
select
  m.Z_PK as message_pk,
  datetime(m.ZDATERECEIVED + 978307200, 'unixepoch') as received_at,
  m.ZFROMHEADER as from_header,
  c.ZTO as to_header,
  m.ZSUBJECT as subject,
  m.ZSNIPPET as snippet
from ZMESSAGE m
join ZMESSAGECONTENT c on c.Z_PK = m.ZCONTENT
order by m.ZDATERECEIVED desc
limit 50;
```

### Message Body

```sql
select
  m.Z_PK as message_pk,
  m.ZSUBJECT as subject,
  c.ZBODYTEXT as body_text,
  c.ZBODYHTML as body_html
from ZMESSAGE m
join ZMESSAGECONTENT c on c.Z_PK = m.ZCONTENT
where m.Z_PK = ?;
```

Agent policy recommendation:

- Prefer `ZBODYTEXT` when present.
- Fall back to sanitized text extracted from `ZBODYHTML`.
- Do not execute or load remote resources from HTML.

### Downloaded Attachments With Local Paths

```sql
select
  a.Z_PK as attachment_pk,
  a.ZCONTENT as content_pk,
  a.ZFILENAME as filename,
  a.ZMIMETYPE as mime_type,
  a.ZSIZE as size_bytes,
  a.ZINLINE as inline_flag,
  '/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Attachments/p' ||
    a.Z_PK || '/' || a.ZFILENAME as local_path
from ZATTACHMENT a
where a.ZDOWNLOADED = 1
  and a.ZFILENAME is not null
order by a.Z_PK desc;
```

### Attachments For A Message

```sql
select
  m.Z_PK as message_pk,
  m.ZSUBJECT as subject,
  a.Z_PK as attachment_pk,
  a.ZFILENAME,
  a.ZMIMETYPE,
  a.ZSIZE,
  a.ZDOWNLOADED,
  '/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Attachments/p' ||
    a.Z_PK || '/' || a.ZFILENAME as expected_local_path
from ZMESSAGE m
join ZMESSAGECONTENT c on c.Z_PK = m.ZCONTENT
join ZATTACHMENT a on a.ZCONTENT = c.Z_PK
where m.Z_PK = ?;
```

### Messages With Attachments

```sql
select
  m.Z_PK as message_pk,
  datetime(m.ZDATERECEIVED + 978307200, 'unixepoch') as received_at,
  m.ZFROMHEADER,
  m.ZSUBJECT,
  count(a.Z_PK) as attachment_count,
  sum(case when a.ZDOWNLOADED = 1 then 1 else 0 end) as downloaded_count
from ZMESSAGE m
join ZMESSAGECONTENT c on c.Z_PK = m.ZCONTENT
left join ZATTACHMENT a on a.ZCONTENT = c.Z_PK
where m.ZHASATTACHMENT = 1
group by m.Z_PK
order by m.ZDATERECEIVED desc
limit 100;
```

## macOS Permissions

Agents launched from another app may not be able to read under `~/Library/Containers` without macOS privacy permission.

Grant Full Disk Access to the process that launches the agents:

```text
System Settings -> Privacy & Security -> Full Disk Access
```

Common candidates:

- Terminal
- iTerm
- Cursor
- VS Code
- Codex desktop app
- Any agent runner application

Failure symptom:

```text
unable to open database file
permission denied
operation not permitted
```

If shell access works but an app-launched agent fails, it is probably a TCC/Full Disk Access issue, not a Mimestream schema issue.

## Safety Rules For Agents

Agents should follow these rules:

1. Open SQLite with `mode=ro`.
2. Never write inside the Mimestream container.
3. Never modify, delete, checkpoint, vacuum, reindex, or migrate `Mimestream.sqlite`.
4. Never open attachments for execution. Treat all attachments as untrusted content.
5. Extract text from attachments in a temporary workspace, not in the cache directory.
6. Prefer snapshots for indexing or batch jobs.
7. Sanitize HTML email bodies before feeding them to tools that might fetch remote resources.
8. Cap result sizes by default. Email tables can grow and message bodies can be large.
9. Redact account identities and signatures unless the user explicitly needs them.
10. Validate expected schema before every run and fail clearly if it changes.

## Suggested Project Structure

For scripts and skills in this repository:

```text
/Users/allennikka/Developer/mimestream-local/
  MIMESTREAM_LOCAL_FINDINGS.md
  scripts/
    doctor
    schema-dump
    query-recent
    export-message
    list-attachments
    snapshot-db
  skills/
    mimestream-local-readonly/
      SKILL.md
  tests/
    fixtures/
    test_schema_contract.py
```

Recommended script responsibilities:

- `doctor`: check paths, permissions, SQLite readability, required tables/columns, and attachment path contract.
- `schema-dump`: emit current schema and counts for diffing after Mimestream updates.
- `snapshot-db`: copy `Mimestream.sqlite`, `Mimestream.sqlite-wal`, and `Mimestream.sqlite-shm` into a temp or configured read-only workspace.
- `query-recent`: return recent messages as JSON.
- `export-message`: return one message as JSON with metadata, body text/html, and attachment refs.
- `list-attachments`: return downloaded attachments and verify local path existence.

## Breaking Change Detection

The most likely breakage points:

1. Container path changes.
2. SQLite database filename changes.
3. Core Data schema changes: table or column renames.
4. Join model changes.
5. Attachment cache path changes.
6. Timestamp representation changes.
7. macOS Full Disk Access/TCC permission changes.

A `doctor` script should verify:

```text
exists: /Users/allennikka/Library/Containers/com.mimestream.Mimestream
exists: /Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream
exists: Mimestream.sqlite
readable: Mimestream.sqlite in SQLite mode=ro
tables: ZMESSAGE, ZMESSAGECONTENT, ZATTACHMENT, ZACCOUNT, ZMAILBOX
columns: ZMESSAGE.Z_PK, ZMESSAGE.ZCONTENT, ZMESSAGE.ZDATERECEIVED, ZMESSAGE.ZSUBJECT
columns: ZMESSAGECONTENT.Z_PK, ZMESSAGECONTENT.ZBODYHTML, ZMESSAGECONTENT.ZBODYTEXT
columns: ZATTACHMENT.Z_PK, ZATTACHMENT.ZCONTENT, ZATTACHMENT.ZDOWNLOADED, ZATTACHMENT.ZFILENAME
query: count rows from key tables
query: sample message join returns rows
query: downloaded attachment path exists for at least one downloaded attachment, if any are available
```

Recommended JSON output shape:

```json
{
  "ok": true,
  "paths": {
    "db": ".../Mimestream.sqlite",
    "attachments": ".../Attachments"
  },
  "counts": {
    "messages": 18894,
    "contents": 18894,
    "attachments": 7442,
    "downloaded_attachments": 2861
  },
  "schema": {
    "required_tables_ok": true,
    "required_columns_ok": true
  },
  "attachment_contract": {
    "checked": true,
    "sample_path_exists": true
  }
}
```

## Debugging Playbook

### Cannot Find Database

Run:

```bash
find "$HOME/Library/Containers/com.mimestream.Mimestream" -name 'Mimestream.sqlite' -print
find "$HOME/Library" -maxdepth 5 -iname '*mimestream*' -print
```

If the database moved, update the configured path and rerun `doctor`.

### Permission Denied

Run from the same process environment as the agent:

```bash
ls -lah "/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Mimestream.sqlite"
sqlite3 "file:/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application%20Support/Mimestream/Mimestream.sqlite?mode=ro" "select count(*) from ZMESSAGE;"
```

If shell succeeds but app agent fails, grant Full Disk Access to the app.

### Query Fails With Missing Table Or Column

Dump schema:

```bash
sqlite3 "/Users/allennikka/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream/Mimestream.sqlite" ".schema" > /tmp/mimestream-schema.sql
```

Compare with the assumptions in this document. Focus on:

```text
ZMESSAGE
ZMESSAGECONTENT
ZATTACHMENT
```

### Attachment Path Does Not Exist

Check whether it is downloaded:

```sql
select Z_PK, ZDOWNLOADED, ZFILENAME, ZMIMETYPE, ZSIZE
from ZATTACHMENT
where Z_PK = ?;
```

If `ZDOWNLOADED = 0`, the file is not expected to exist locally. If `ZDOWNLOADED = 1` but the file is missing, rescan `Attachments` for the filename and compare directory naming.

### Bodies Are Missing Or Empty

Check HTML and text body availability:

```sql
select
  count(*) as total,
  sum(case when length(ifnull(ZBODYHTML, '')) > 0 then 1 else 0 end) as with_html,
  sum(case when length(ifnull(ZBODYTEXT, '')) > 0 then 1 else 0 end) as with_text
from ZMESSAGECONTENT;
```

Current observation: HTML bodies are much more complete than text bodies.

## Minimal Schema Contract

A future script should treat this as the minimum supported contract:

```json
{
  "tables": {
    "ZMESSAGE": ["Z_PK", "ZCONTENT", "ZACCOUNT", "ZTHREAD", "ZDATERECEIVED", "ZDATESENT", "ZFROMHEADER", "ZSUBJECT", "ZSNIPPET", "ZSERVERID", "ZHASATTACHMENT"],
    "ZMESSAGECONTENT": ["Z_PK", "ZMESSAGE", "ZBODYHTML", "ZBODYTEXT", "ZTO", "ZCC", "ZBCC", "ZSENDER", "ZMESSAGEID", "ZINREPLYTO", "ZREFERENCES"],
    "ZATTACHMENT": ["Z_PK", "ZCONTENT", "ZDOWNLOADED", "ZINLINE", "ZSIZE", "ZFILENAME", "ZMIMETYPE", "ZSERVERID"],
    "ZACCOUNT": ["Z_PK", "ZPROFILE", "ZNAME", "ZUSERID"],
    "ZMAILBOX": ["Z_PK", "ZACCOUNT", "ZROLE", "ZSERVERID", "ZNAME"]
  },
  "joins": {
    "message_content": "ZMESSAGE.ZCONTENT = ZMESSAGECONTENT.Z_PK",
    "content_attachments": "ZATTACHMENT.ZCONTENT = ZMESSAGECONTENT.Z_PK"
  },
  "attachment_path": "Attachments/p{ZATTACHMENT.Z_PK}/{ZATTACHMENT.ZFILENAME}",
  "timestamp_epoch": "Core Data absolute time, add 978307200 for Unix time"
}
```

## Notes For Skill Design

An agent skill should expose a small, safe vocabulary:

- "Search recent mail" -> bounded query over metadata/body text.
- "Open message" -> one message by `message_pk` or `ZMESSAGEID`.
- "List attachments" -> metadata plus verified local paths.
- "Extract attachment text" -> copy file to temp, parse there, return text and provenance.
- "Doctor" -> validate paths/schema/permissions and explain what broke.

The skill should explicitly forbid:

- database writes,
- attachment execution,
- modifying Mimestream caches,
- raw bulk export without a user-specified scope,
- network loading from email HTML.

## Commands Used During Investigation

Find app:

```bash
mdfind "kMDItemCFBundleIdentifier == 'com.mimestream.Mimestream'"
```

Find containers:

```bash
ls -la ~/Library/Containers | rg -i 'mimestream|mime'
ls -la ~/Library/Group\ Containers | rg -i 'mimestream|mime'
find ~/Library -maxdepth 4 \( -iname '*mimestream*' -o -iname '*mime stream*' \) 2>/dev/null
```

Find SQLite databases:

```bash
find ~/Library/Containers/com.mimestream.Mimestream \
  ~/Library/Group\ Containers/group.com.mimestream.Mimestream \
  -type f \( -iname '*.sqlite' -o -iname '*.sqlite3' -o -iname '*.db' -o -iname '*.storedata' -o -iname '*.wal' \) 2>/dev/null
```

Inspect tables:

```bash
sqlite3 ~/Library/Containers/com.mimestream.Mimestream/Data/Library/Application\ Support/Mimestream/Mimestream.sqlite '.tables'
```

Inspect key table columns:

```bash
sqlite3 ~/Library/Containers/com.mimestream.Mimestream/Data/Library/Application\ Support/Mimestream/Mimestream.sqlite \
  "PRAGMA table_info(ZMESSAGE); PRAGMA table_info(ZMESSAGECONTENT); PRAGMA table_info(ZATTACHMENT);"
```

Count rows:

```bash
sqlite3 ~/Library/Containers/com.mimestream.Mimestream/Data/Library/Application\ Support/Mimestream/Mimestream.sqlite \
  "select 'ZMESSAGE', count(*) from ZMESSAGE
   union all select 'ZMESSAGECONTENT', count(*) from ZMESSAGECONTENT
   union all select 'ZATTACHMENT', count(*) from ZATTACHMENT
   union all select 'ZMAILBOX', count(*) from ZMAILBOX
   union all select 'ZACCOUNT', count(*) from ZACCOUNT;"
```

Inspect attachment cache:

```bash
du -sh ~/Library/Containers/com.mimestream.Mimestream/Data/Library/Application\ Support/Mimestream/Attachments
find ~/Library/Containers/com.mimestream.Mimestream/Data/Library/Application\ Support/Mimestream/Attachments -type f | wc -l
```

## Open Questions

These are not blockers, but should be resolved while building scripts:

1. Whether `ZATTACHMENT.Z_FOK_CONTENT` has a stable meaning that matters for inline content groups.
2. Whether mailbox membership is represented through `Z_11USERMAILBOXES` or another Core Data join table, and how best to expose labels/folders.
3. Whether Mimestream ever stores raw RFC822 source locally outside `ZMESSAGECONTENT`.
4. Whether all attachments use `p<ZATTACHMENT.Z_PK>` after future updates or only the current cache generation.
5. Whether message deletions leave orphaned attachment cache files.
