#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///

import argparse
import json
import socket
import sys
import uuid
from pathlib import Path


DEFAULT_SOCKET = Path.home() / "Library/Application Support/mimestream-local/broker.sock"


class BrokerClientError(RuntimeError):
    pass


def send_request(socket_path, method, params=None, request_id=None):
    socket_path = Path(socket_path).expanduser()
    request = {
        "id": request_id or str(uuid.uuid4()),
        "method": method,
        "params": params or {},
    }
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        try:
            client.connect(str(socket_path))
        except OSError as exc:
            raise BrokerClientError(f"Could not connect to broker socket {socket_path}: {exc}") from exc
        client.sendall(json.dumps(request, separators=(",", ":")).encode("utf-8") + b"\n")
        chunks = []
        while True:
            chunk = client.recv(65536)
            if not chunk:
                break
            chunks.append(chunk)
            if b"\n" in chunk:
                break
    if not chunks:
        raise BrokerClientError("Broker returned no response.")
    response = json.loads(b"".join(chunks).decode("utf-8"))
    if not response.get("ok"):
        error = response.get("error") or {}
        raise BrokerClientError(f"{error.get('code', 'broker_error')}: {error.get('message', 'unknown broker error')}")
    return response["result"]


def build_parser():
    parser = argparse.ArgumentParser(description="Query the native Mimestream Local Broker over its Unix socket.")
    parser.add_argument("--socket", default=str(DEFAULT_SOCKET), help="Path to broker Unix socket")
    subparsers = parser.add_subparsers(dest="command", required=True)

    subparsers.add_parser("help", help="Show broker transport, safety, and method summary")
    subparsers.add_parser("methods", help="Show machine-readable broker API documentation")
    subparsers.add_parser("version", help="Show broker app and protocol version")
    subparsers.add_parser("doctor", help="Validate broker access to Mimestream data")
    subparsers.add_parser("accounts", help="List connected Mimestream accounts")

    recent = subparsers.add_parser("recent", help="List recent messages")
    recent.add_argument("--limit", type=int, default=20)
    add_account_filters(recent)

    search = subparsers.add_parser("search", help="Search cached messages")
    search.add_argument("--q", required=True)
    search.add_argument("--limit", type=int, default=20)
    add_account_filters(search)

    message = subparsers.add_parser("message", help="Read one message")
    message.add_argument("--message-pk", type=int, required=True)

    attachments = subparsers.add_parser("attachments", help="List message attachments")
    attachments.add_argument("--message-pk", type=int, required=True)

    downloaded = subparsers.add_parser("downloaded-attachments", help="List downloaded attachments")
    downloaded.add_argument("--limit", type=int, default=100)
    add_account_filters(downloaded)

    copy_attachment = subparsers.add_parser("copy-attachment", help="Copy a downloaded attachment by attachment_pk")
    copy_attachment.add_argument("--attachment-pk", type=int, required=True)

    subparsers.add_parser("schema-contract", help="Dump current broker schema contract")
    return parser


def add_account_filters(parser):
    parser.add_argument("--account-pk", type=int, help="Filter by ZACCOUNT.Z_PK")
    parser.add_argument("--account", help="Filter by exact account display name, case-insensitive")
    parser.add_argument("--address", help="Filter by exact identity email address, case-insensitive")


def account_params(args):
    params = {}
    if getattr(args, "account_pk", None) is not None:
        params["account_pk"] = args.account_pk
    if getattr(args, "account", None):
        params["account"] = args.account
    if getattr(args, "address", None):
        params["address"] = args.address
    return params


def request_for_args(args):
    if args.command == "help":
        return "help", {}
    if args.command == "methods":
        return "methods", {}
    if args.command == "version":
        return "version", {}
    if args.command == "doctor":
        return "doctor", {}
    if args.command == "accounts":
        return "accounts", {}
    if args.command == "recent":
        return "recent", {"limit": args.limit, **account_params(args)}
    if args.command == "search":
        return "search", {"q": args.q, "limit": args.limit, **account_params(args)}
    if args.command == "message":
        return "message", {"message_pk": args.message_pk}
    if args.command == "attachments":
        return "attachments", {"message_pk": args.message_pk}
    if args.command == "downloaded-attachments":
        return "downloaded_attachments", {"limit": args.limit, **account_params(args)}
    if args.command == "copy-attachment":
        return "copy_attachment", {"attachment_pk": args.attachment_pk}
    if args.command == "schema-contract":
        return "schema_contract", {}
    raise BrokerClientError(f"Unsupported command: {args.command}")


def main(argv=None):
    args = build_parser().parse_args(argv)
    method, params = request_for_args(args)
    payload = send_request(args.socket, method, params)
    output = json.dumps(payload, indent=2, ensure_ascii=False)
    if argv is None:
        print(output)
    return output


if __name__ == "__main__":
    try:
        main()
    except BrokerClientError as exc:
        print(f"Error: {exc}", file=sys.stderr)
        raise SystemExit(1)
