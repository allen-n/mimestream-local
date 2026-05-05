# Mimestream Schema Reference

Primary tables:

- `ZMESSAGE`: message metadata, dates, flags, subject, sender header, snippet.
- `ZMESSAGECONTENT`: body HTML/text and message headers.
- `ZATTACHMENT`: attachment metadata; files are stored outside the DB.
- `ZACCOUNT`: account records.
- `ZIDENTITY`: account identity/email address records.
- `ZMAILBOX`: mailbox/label metadata.

Core joins:

```text
ZMESSAGE.ZCONTENT        = ZMESSAGECONTENT.Z_PK
ZMESSAGECONTENT.ZMESSAGE = ZMESSAGE.Z_PK
ZATTACHMENT.ZCONTENT     = ZMESSAGECONTENT.Z_PK
ZMESSAGE.ZACCOUNT        = ZACCOUNT.Z_PK
ZIDENTITY.ZACCOUNT       = ZACCOUNT.Z_PK
ZMAILBOX.ZACCOUNT        = ZACCOUNT.Z_PK
```

Attachment path contract:

```text
Attachments/p<ZATTACHMENT.Z_PK>/<ZATTACHMENT.ZFILENAME>
```

Core Data timestamp conversion:

```sql
datetime(ZDATERECEIVED + 978307200, 'unixepoch')
```

Minimum required script contract:

```json
{
  "ZMESSAGE": ["Z_PK", "ZCONTENT", "ZACCOUNT", "ZTHREAD", "ZDATERECEIVED", "ZDATESENT", "ZFROMHEADER", "ZSUBJECT", "ZSNIPPET", "ZSERVERID", "ZHASATTACHMENT"],
  "ZMESSAGECONTENT": ["Z_PK", "ZMESSAGE", "ZBODYHTML", "ZBODYTEXT", "ZTO", "ZCC", "ZBCC", "ZSENDER", "ZMESSAGEID", "ZINREPLYTO", "ZREFERENCES"],
  "ZATTACHMENT": ["Z_PK", "ZCONTENT", "ZDOWNLOADED", "ZINLINE", "ZSIZE", "ZFILENAME", "ZMIMETYPE", "ZSERVERID"],
  "ZACCOUNT": ["Z_PK", "ZPROFILE", "ZNAME", "ZUSERID"],
  "ZMAILBOX": ["Z_PK", "ZACCOUNT", "ZROLE", "ZSERVERID", "ZNAME"]
}
```

Use `scripts/mimestream_query.py schema-contract` to dump the current live schema.

