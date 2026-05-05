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

REQUIRED_COLUMNS = {
    "ZMESSAGE": [
        "Z_PK",
        "ZCONTENT",
        "ZACCOUNT",
        "ZTHREAD",
        "ZDATERECEIVED",
        "ZDATESENT",
        "ZFROMHEADER",
        "ZSUBJECT",
        "ZSNIPPET",
        "ZSERVERID",
        "ZHASATTACHMENT",
    ],
    "ZMESSAGECONTENT": [
        "Z_PK",
        "ZMESSAGE",
        "ZBODYHTML",
        "ZBODYTEXT",
        "ZTO",
        "ZCC",
        "ZBCC",
        "ZSENDER",
        "ZMESSAGEID",
        "ZINREPLYTO",
        "ZREFERENCES",
    ],
    "ZATTACHMENT": [
        "Z_PK",
        "ZCONTENT",
        "ZDOWNLOADED",
        "ZINLINE",
        "ZSIZE",
        "ZFILENAME",
        "ZMIMETYPE",
        "ZSERVERID",
    ],
    "ZACCOUNT": ["Z_PK", "ZPROFILE", "ZNAME", "ZUSERID"],
    "ZMAILBOX": ["Z_PK", "ZACCOUNT", "ZROLE", "ZSERVERID", "ZNAME"],
}


def connect_readonly(db_path):
    path = Path(db_path).expanduser().resolve()
    uri = f"file:{path.as_posix()}?mode=ro"
    conn = sqlite3.connect(uri, uri=True)
    conn.row_factory = sqlite3.Row
    return conn


def table_columns(conn, table):
    return [row["name"] for row in conn.execute(f"pragma table_info({table})")]


def first_downloaded_attachment(conn):
    return conn.execute(
        """
        select Z_PK as attachment_pk, ZFILENAME as filename
        from ZATTACHMENT
        where ZDOWNLOADED = 1
          and ZFILENAME is not null
        order by Z_PK desc
        limit 1
        """
    ).fetchone()


def run_doctor(db_path=DEFAULT_DB, attachments_dir=DEFAULT_ATTACHMENTS):
    db_path = Path(db_path).expanduser()
    attachments_dir = Path(attachments_dir).expanduser()
    errors = []
    warnings = []

    paths = {
        "db": str(db_path),
        "db_exists": db_path.is_file(),
        "db_readable": False,
        "attachments": str(attachments_dir),
        "attachments_exists": attachments_dir.is_dir(),
    }

    schema = {
        "required_tables_ok": False,
        "required_columns_ok": False,
        "missing_tables": [],
        "missing_columns": {},
    }
    counts = {}
    attachment_contract = {
        "checked": False,
        "sample_path": None,
        "sample_path_exists": None,
    }

    if not db_path.is_file():
        errors.append(f"Database not found: {db_path}")
    if not attachments_dir.is_dir():
        warnings.append(f"Attachments directory not found: {attachments_dir}")

    if errors:
        return {
            "ok": False,
            "paths": paths,
            "counts": counts,
            "schema": schema,
            "attachment_contract": attachment_contract,
            "errors": errors,
            "warnings": warnings,
        }

    try:
        with connect_readonly(db_path) as conn:
            paths["db_readable"] = True
            actual_tables = {
                row["name"]
                for row in conn.execute("select name from sqlite_master where type='table'")
            }
            schema["missing_tables"] = sorted(set(REQUIRED_COLUMNS) - actual_tables)
            schema["required_tables_ok"] = not schema["missing_tables"]

            for table, required in REQUIRED_COLUMNS.items():
                if table not in actual_tables:
                    continue
                actual_columns = set(table_columns(conn, table))
                missing = sorted(set(required) - actual_columns)
                if missing:
                    schema["missing_columns"][table] = missing
            schema["required_columns_ok"] = not schema["missing_columns"]

            if schema["required_tables_ok"]:
                counts = {
                    "messages": conn.execute("select count(*) from ZMESSAGE").fetchone()[0],
                    "contents": conn.execute("select count(*) from ZMESSAGECONTENT").fetchone()[0],
                    "attachments": conn.execute("select count(*) from ZATTACHMENT").fetchone()[0],
                    "downloaded_attachments": conn.execute(
                        "select count(*) from ZATTACHMENT where ZDOWNLOADED = 1"
                    ).fetchone()[0],
                    "html_bodies": conn.execute(
                        "select count(*) from ZMESSAGECONTENT where length(ifnull(ZBODYHTML, '')) > 0"
                    ).fetchone()[0],
                    "text_bodies": conn.execute(
                        "select count(*) from ZMESSAGECONTENT where length(ifnull(ZBODYTEXT, '')) > 0"
                    ).fetchone()[0],
                }

            if schema["required_columns_ok"]:
                sample = first_downloaded_attachment(conn)
                attachment_contract["checked"] = True
                if sample is None:
                    warnings.append("No downloaded attachment rows available to verify attachment path contract.")
                else:
                    sample_path = attachments_dir / f"p{sample['attachment_pk']}" / sample["filename"]
                    attachment_contract["sample_path"] = str(sample_path)
                    attachment_contract["sample_path_exists"] = sample_path.is_file()
                    if not sample_path.is_file():
                        errors.append(f"Downloaded attachment path did not exist: {sample_path}")
    except sqlite3.Error as exc:
        errors.append(f"SQLite read-only check failed: {exc}")

    ok = not errors and schema["required_tables_ok"] and schema["required_columns_ok"]
    return {
        "ok": ok,
        "paths": paths,
        "counts": counts,
        "schema": schema,
        "attachment_contract": attachment_contract,
        "errors": errors,
        "warnings": warnings,
    }


def build_parser():
    parser = argparse.ArgumentParser(description="Validate local Mimestream read-only access, schema, and attachment cache contract.")
    parser.add_argument("--db", default=str(DEFAULT_DB), help="Path to Mimestream.sqlite")
    parser.add_argument("--attachments", default=str(DEFAULT_ATTACHMENTS), help="Path to Mimestream Attachments directory")
    parser.add_argument("--json", action="store_true", help="Emit JSON. This is the default for agent use.")
    return parser


def main(argv=None):
    args = build_parser().parse_args(argv)
    payload = run_doctor(args.db, args.attachments)
    output = json.dumps(payload, indent=2, ensure_ascii=False)
    if argv is None:
        print(output)
    return output


if __name__ == "__main__":
    main()
