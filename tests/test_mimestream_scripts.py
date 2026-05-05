import importlib.util
import json
import socket
import sqlite3
import tempfile
import threading
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SKILL_SCRIPTS = ROOT / ".agents" / "skills" / "mimestream-local-readonly" / "scripts"
DIRECT_DB_TOOLS = ROOT / "dev-tools" / "direct-db"


def load_script(path):
    spec = importlib.util.spec_from_file_location(path.name.replace(".py", ""), path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def load_skill_script(name):
    return load_script(SKILL_SCRIPTS / name)


def load_direct_db_tool(name):
    return load_script(DIRECT_DB_TOOLS / name)


def build_fixture(root):
    db_path = root / "Mimestream.sqlite"
    attachments_dir = root / "Attachments"
    attachments_dir.mkdir()

    conn = sqlite3.connect(db_path)
    conn.executescript(
        """
        create table ZMESSAGE (
            Z_PK integer primary key,
            ZCONTENT integer,
            ZACCOUNT integer,
            ZTHREAD integer,
            ZDATERECEIVED timestamp,
            ZDATESENT timestamp,
            ZFROMHEADER varchar,
            ZSUBJECT varchar,
            ZSNIPPET varchar,
            ZSERVERID varchar,
            ZHASATTACHMENT integer
        );
        create table ZMESSAGECONTENT (
            Z_PK integer primary key,
            ZMESSAGE integer,
            ZBODYHTML varchar,
            ZBODYTEXT varchar,
            ZTO varchar,
            ZCC varchar,
            ZBCC varchar,
            ZSENDER varchar,
            ZMESSAGEID varchar,
            ZINREPLYTO varchar,
            ZREFERENCES varchar
        );
        create table ZATTACHMENT (
            Z_PK integer primary key,
            ZCONTENT integer,
            ZDOWNLOADED integer,
            ZINLINE integer,
            ZSIZE integer,
            ZFILENAME varchar,
            ZMIMETYPE varchar,
            ZSERVERID varchar
        );
        create table ZACCOUNT (
            Z_PK integer primary key,
            ZPROFILE integer,
            ZNAME varchar,
            ZUSERID varchar
        );
        create table ZMAILBOX (
            Z_PK integer primary key,
            ZACCOUNT integer,
            ZROLE varchar,
            ZSERVERID varchar,
            ZNAME varchar
        );
        """
    )
    conn.execute(
        """
        insert into ZMESSAGE
        (Z_PK, ZCONTENT, ZACCOUNT, ZTHREAD, ZDATERECEIVED, ZDATESENT, ZFROMHEADER, ZSUBJECT, ZSNIPPET, ZSERVERID, ZHASATTACHMENT)
        values (10, 20, 1, 30, 0, 10, 'Sender <sender@example.com>', 'Hello', 'Short snippet', 'server-10', 1)
        """
    )
    conn.execute(
        """
        insert into ZMESSAGECONTENT
        (Z_PK, ZMESSAGE, ZBODYHTML, ZBODYTEXT, ZTO, ZCC, ZBCC, ZSENDER, ZMESSAGEID, ZINREPLYTO, ZREFERENCES)
        values (20, 10, '<p>Hello</p>', 'Hello', 'you@example.com', null, null, 'sender@example.com', '<m1@example.com>', null, null)
        """
    )
    conn.execute(
        """
        insert into ZATTACHMENT
        (Z_PK, ZCONTENT, ZDOWNLOADED, ZINLINE, ZSIZE, ZFILENAME, ZMIMETYPE, ZSERVERID)
        values (40, 20, 1, 0, 5, 'note.txt', 'text/plain', 'att-40')
        """
    )
    conn.commit()
    conn.close()

    attachment_path = attachments_dir / "p40" / "note.txt"
    attachment_path.parent.mkdir()
    attachment_path.write_text("hello", encoding="utf-8")
    return db_path, attachments_dir


class MimestreamScriptTests(unittest.TestCase):
    def test_doctor_validates_schema_counts_and_attachment_contract(self):
        doctor = load_direct_db_tool("mimestream_doctor.py")
        with tempfile.TemporaryDirectory() as tmp:
            db_path, attachments_dir = build_fixture(Path(tmp))

            result = doctor.run_doctor(db_path=db_path, attachments_dir=attachments_dir)

        self.assertTrue(result["ok"])
        self.assertEqual(result["counts"]["messages"], 1)
        self.assertEqual(result["counts"]["downloaded_attachments"], 1)
        self.assertTrue(result["schema"]["required_tables_ok"])
        self.assertTrue(result["schema"]["required_columns_ok"])
        self.assertTrue(result["attachment_contract"]["sample_path_exists"])

    def test_query_recent_returns_json_ready_message_metadata(self):
        query = load_direct_db_tool("mimestream_query.py")
        with tempfile.TemporaryDirectory() as tmp:
            db_path, attachments_dir = build_fixture(Path(tmp))

            rows = query.recent_messages(db_path=db_path, attachments_dir=attachments_dir, limit=5)

        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["message_pk"], 10)
        self.assertEqual(rows[0]["received_at"], "2001-01-01 00:00:00")
        self.assertEqual(rows[0]["subject"], "Hello")
        self.assertEqual(rows[0]["attachment_count"], 1)

    def test_query_message_includes_body_and_verified_attachment_path(self):
        query = load_direct_db_tool("mimestream_query.py")
        with tempfile.TemporaryDirectory() as tmp:
            db_path, attachments_dir = build_fixture(Path(tmp))

            message = query.get_message(db_path=db_path, attachments_dir=attachments_dir, message_pk=10)

        self.assertEqual(message["message_pk"], 10)
        self.assertEqual(message["body_text"], "Hello")
        self.assertEqual(message["attachments"][0]["attachment_pk"], 40)
        self.assertTrue(message["attachments"][0]["local_path_exists"])

    def test_cli_outputs_json(self):
        query = load_direct_db_tool("mimestream_query.py")
        with tempfile.TemporaryDirectory() as tmp:
            db_path, attachments_dir = build_fixture(Path(tmp))

            output = query.main(
                [
                    "--db",
                    str(db_path),
                    "--attachments",
                    str(attachments_dir),
                    "message",
                    "--message-pk",
                    "10",
                ]
            )

        parsed = json.loads(output)
        self.assertEqual(parsed["message_pk"], 10)

    def test_broker_client_sends_socket_request_and_returns_result(self):
        client_script = load_skill_script("mimestream_broker_client.py")
        with tempfile.TemporaryDirectory() as tmp:
            socket_path = Path(tmp) / "broker.sock"
            ready = threading.Event()

            def serve_once():
                with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
                    server.bind(str(socket_path))
                    server.listen(1)
                    ready.set()
                    conn, _ = server.accept()
                    with conn:
                        request = json.loads(conn.recv(65536).decode("utf-8"))
                        self.assertEqual(request["method"], "recent")
                        self.assertEqual(request["params"]["limit"], 2)
                        response = {
                            "id": request["id"],
                            "ok": True,
                            "result": [{"message_pk": 10}],
                        }
                        conn.sendall(json.dumps(response).encode("utf-8") + b"\n")

            thread = threading.Thread(target=serve_once)
            thread.start()
            self.assertTrue(ready.wait(timeout=2))

            output = client_script.main(["--socket", str(socket_path), "recent", "--limit", "2"])
            thread.join(timeout=2)

        parsed = json.loads(output)
        self.assertEqual(parsed[0]["message_pk"], 10)

    def test_broker_client_sends_accounts_method(self):
        client_script = load_skill_script("mimestream_broker_client.py")
        request = client_script.request_for_args(client_script.build_parser().parse_args(["accounts"]))
        self.assertEqual(request, ("accounts", {}))

    def test_broker_client_sends_account_filters(self):
        client_script = load_skill_script("mimestream_broker_client.py")

        recent = client_script.request_for_args(
            client_script.build_parser().parse_args(["recent", "--account", "Bluestone", "--account-pk", "8", "--limit", "2"])
        )
        search = client_script.request_for_args(
            client_script.build_parser().parse_args(["search", "--q", "invoice", "--address", "allen@example.com"])
        )

        self.assertEqual(recent, ("recent", {"limit": 2, "account": "Bluestone", "account_pk": 8}))
        self.assertEqual(search, ("search", {"q": "invoice", "limit": 20, "address": "allen@example.com"}))

    def test_broker_client_sends_version_method(self):
        client_script = load_skill_script("mimestream_broker_client.py")
        request = client_script.request_for_args(client_script.build_parser().parse_args(["version"]))
        self.assertEqual(request, ("version", {}))

    def test_broker_client_sends_documentation_methods(self):
        client_script = load_skill_script("mimestream_broker_client.py")

        help_request = client_script.request_for_args(client_script.build_parser().parse_args(["help"]))
        methods_request = client_script.request_for_args(client_script.build_parser().parse_args(["methods"]))

        self.assertEqual(help_request, ("help", {}))
        self.assertEqual(methods_request, ("methods", {}))


if __name__ == "__main__":
    unittest.main()
