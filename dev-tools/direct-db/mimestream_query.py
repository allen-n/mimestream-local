#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///

import argparse
import json
import sqlite3
from pathlib import Path


DEFAULT_BASE = Path.home() / "Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream"
DEFAULT_DB = DEFAULT_BASE / "Mimestream.sqlite"
DEFAULT_ATTACHMENTS = DEFAULT_BASE / "Attachments"
CORE_DATA_UNIX_OFFSET = 978307200


def connect_readonly(db_path):
    path = Path(db_path).expanduser().resolve()
    uri = f"file:{path.as_posix()}?mode=ro"
    conn = sqlite3.connect(uri, uri=True)
    conn.row_factory = sqlite3.Row
    return conn


def coredata_datetime_sql(column):
    return f"datetime({column} + {CORE_DATA_UNIX_OFFSET}, 'unixepoch')"


def attachment_path(attachments_dir, attachment_pk, filename):
    if not filename:
        return None
    return str(Path(attachments_dir).expanduser() / f"p{attachment_pk}" / filename)


def attach_path_fields(row, attachments_dir):
    local_path = attachment_path(attachments_dir, row["attachment_pk"], row["filename"])
    result = dict(row)
    result["local_path"] = local_path
    result["local_path_exists"] = bool(local_path and Path(local_path).is_file())
    return result


def recent_messages(db_path=DEFAULT_DB, attachments_dir=DEFAULT_ATTACHMENTS, limit=20):
    sql = f"""
        select
          m.Z_PK as message_pk,
          {coredata_datetime_sql("m.ZDATERECEIVED")} as received_at,
          m.ZFROMHEADER as from_header,
          c.ZTO as to_header,
          m.ZSUBJECT as subject,
          m.ZSNIPPET as snippet,
          m.ZHASATTACHMENT as has_attachment,
          count(a.Z_PK) as attachment_count,
          sum(case when a.ZDOWNLOADED = 1 then 1 else 0 end) as downloaded_attachment_count
        from ZMESSAGE m
        join ZMESSAGECONTENT c on c.Z_PK = m.ZCONTENT
        left join ZATTACHMENT a on a.ZCONTENT = c.Z_PK
        group by m.Z_PK
        order by m.ZDATERECEIVED desc
        limit ?
    """
    with connect_readonly(db_path) as conn:
        return [dict(row) for row in conn.execute(sql, (limit,))]


def search_messages(db_path=DEFAULT_DB, attachments_dir=DEFAULT_ATTACHMENTS, query="", limit=20):
    pattern = f"%{query}%"
    sql = f"""
        select
          m.Z_PK as message_pk,
          {coredata_datetime_sql("m.ZDATERECEIVED")} as received_at,
          m.ZFROMHEADER as from_header,
          c.ZTO as to_header,
          m.ZSUBJECT as subject,
          m.ZSNIPPET as snippet,
          m.ZHASATTACHMENT as has_attachment
        from ZMESSAGE m
        join ZMESSAGECONTENT c on c.Z_PK = m.ZCONTENT
        where m.ZSUBJECT like ?
           or m.ZSNIPPET like ?
           or c.ZBODYTEXT like ?
           or c.ZBODYHTML like ?
           or m.ZFROMHEADER like ?
        order by m.ZDATERECEIVED desc
        limit ?
    """
    with connect_readonly(db_path) as conn:
        return [dict(row) for row in conn.execute(sql, (pattern, pattern, pattern, pattern, pattern, limit))]


def list_message_attachments(db_path=DEFAULT_DB, attachments_dir=DEFAULT_ATTACHMENTS, message_pk=None):
    sql = """
        select
          a.Z_PK as attachment_pk,
          a.ZCONTENT as content_pk,
          a.ZFILENAME as filename,
          a.ZMIMETYPE as mime_type,
          a.ZSIZE as size_bytes,
          a.ZINLINE as inline_flag,
          a.ZDOWNLOADED as downloaded,
          a.ZSERVERID as server_id
        from ZMESSAGE m
        join ZMESSAGECONTENT c on c.Z_PK = m.ZCONTENT
        join ZATTACHMENT a on a.ZCONTENT = c.Z_PK
        where m.Z_PK = ?
        order by a.Z_PK
    """
    with connect_readonly(db_path) as conn:
        return [attach_path_fields(row, attachments_dir) for row in conn.execute(sql, (message_pk,))]


def downloaded_attachments(db_path=DEFAULT_DB, attachments_dir=DEFAULT_ATTACHMENTS, limit=100):
    sql = """
        select
          a.Z_PK as attachment_pk,
          a.ZCONTENT as content_pk,
          a.ZFILENAME as filename,
          a.ZMIMETYPE as mime_type,
          a.ZSIZE as size_bytes,
          a.ZINLINE as inline_flag,
          a.ZDOWNLOADED as downloaded,
          a.ZSERVERID as server_id
        from ZATTACHMENT a
        where a.ZDOWNLOADED = 1
          and a.ZFILENAME is not null
        order by a.Z_PK desc
        limit ?
    """
    with connect_readonly(db_path) as conn:
        return [attach_path_fields(row, attachments_dir) for row in conn.execute(sql, (limit,))]


def get_message(db_path=DEFAULT_DB, attachments_dir=DEFAULT_ATTACHMENTS, message_pk=None):
    sql = f"""
        select
          m.Z_PK as message_pk,
          {coredata_datetime_sql("m.ZDATERECEIVED")} as received_at,
          {coredata_datetime_sql("m.ZDATESENT")} as sent_at,
          m.ZFROMHEADER as from_header,
          c.ZSENDER as sender,
          c.ZTO as to_header,
          c.ZCC as cc_header,
          c.ZBCC as bcc_header,
          m.ZSUBJECT as subject,
          m.ZSNIPPET as snippet,
          c.ZBODYTEXT as body_text,
          c.ZBODYHTML as body_html,
          c.ZMESSAGEID as message_id,
          c.ZINREPLYTO as in_reply_to,
          c.ZREFERENCES as references_header,
          m.ZSERVERID as server_id
        from ZMESSAGE m
        join ZMESSAGECONTENT c on c.Z_PK = m.ZCONTENT
        where m.Z_PK = ?
    """
    with connect_readonly(db_path) as conn:
        row = conn.execute(sql, (message_pk,)).fetchone()
    if row is None:
        raise SystemExit(f"No message found for message_pk={message_pk}")
    result = dict(row)
    result["attachments"] = list_message_attachments(db_path, attachments_dir, message_pk)
    return result


def schema_contract(db_path=DEFAULT_DB, attachments_dir=DEFAULT_ATTACHMENTS):
    with connect_readonly(db_path) as conn:
        tables = {
            row["name"]: [
                column["name"]
                for column in conn.execute(f"pragma table_info({row['name']})")
            ]
            for row in conn.execute("select name from sqlite_master where type='table' order by name")
        }
    return {
        "db_path": str(Path(db_path).expanduser()),
        "attachments_dir": str(Path(attachments_dir).expanduser()),
        "tables": tables,
        "joins": {
            "message_content": "ZMESSAGE.ZCONTENT = ZMESSAGECONTENT.Z_PK",
            "content_attachments": "ZATTACHMENT.ZCONTENT = ZMESSAGECONTENT.Z_PK",
        },
        "attachment_path": "Attachments/p{ZATTACHMENT.Z_PK}/{ZATTACHMENT.ZFILENAME}",
        "timestamp_epoch": "Core Data absolute time; add 978307200 for Unix time",
    }


def build_parser():
    parser = argparse.ArgumentParser(description="Read local Mimestream SQLite data in read-only mode and emit JSON.")
    parser.add_argument("--db", default=str(DEFAULT_DB), help="Path to Mimestream.sqlite")
    parser.add_argument("--attachments", default=str(DEFAULT_ATTACHMENTS), help="Path to Mimestream Attachments directory")
    subparsers = parser.add_subparsers(dest="command", required=True)

    recent = subparsers.add_parser("recent", help="List recent messages")
    recent.add_argument("--limit", type=int, default=20)

    search = subparsers.add_parser("search", help="Search message subject, snippet, sender, and cached bodies")
    search.add_argument("--q", required=True)
    search.add_argument("--limit", type=int, default=20)

    message = subparsers.add_parser("message", help="Read one message by local ZMESSAGE.Z_PK")
    message.add_argument("--message-pk", type=int, required=True)

    attachments = subparsers.add_parser("attachments", help="List attachments for one message")
    attachments.add_argument("--message-pk", type=int, required=True)

    downloaded = subparsers.add_parser("downloaded-attachments", help="List downloaded attachments")
    downloaded.add_argument("--limit", type=int, default=100)

    subparsers.add_parser("schema-contract", help="Dump current schema and known contracts")
    return parser


def main(argv=None):
    args = build_parser().parse_args(argv)
    db_path = Path(args.db).expanduser()
    attachments_dir = Path(args.attachments).expanduser()

    if args.command == "recent":
        payload = recent_messages(db_path, attachments_dir, args.limit)
    elif args.command == "search":
        payload = search_messages(db_path, attachments_dir, args.q, args.limit)
    elif args.command == "message":
        payload = get_message(db_path, attachments_dir, args.message_pk)
    elif args.command == "attachments":
        payload = list_message_attachments(db_path, attachments_dir, args.message_pk)
    elif args.command == "downloaded-attachments":
        payload = downloaded_attachments(db_path, attachments_dir, args.limit)
    elif args.command == "schema-contract":
        payload = schema_contract(db_path, attachments_dir)
    else:
        raise SystemExit(f"Unsupported command: {args.command}")

    output = json.dumps(payload, indent=2, ensure_ascii=False)
    if argv is None:
        print(output)
    return output


if __name__ == "__main__":
    main()
