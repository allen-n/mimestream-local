import Foundation
import Testing
import SQLite3
@testable import MimestreamLocalBrokerCore

@Suite
struct BrokerTests {
    @Test
    func doctorValidatesFixtureSchemaCountsAndAttachmentPath() throws {
        let fixture = try Fixture()
        let broker = Broker(config: fixture.config)

        let result = try broker.doctor()

        #expect(result["ok"] as? Bool == true)
        let counts = try #require(result["counts"] as? [String: Any])
        #expect(counts["messages"] as? Int64 == 2)
        #expect(counts["downloaded_attachments"] as? Int64 == 1)
        let contract = try #require(result["attachment_contract"] as? [String: Any])
        #expect(contract["sample_path_exists"] as? Bool == true)
    }

    @Test
    func recentReturnsJsonReadyMessageMetadata() throws {
        let fixture = try Fixture()
        let broker = Broker(config: fixture.config)

        let rows = try broker.recent(limit: 5)

        #expect(rows.count == 2)
        #expect(rows[0]["message_pk"] as? Int64 == 11)
        #expect(rows[0]["account_pk"] as? Int64 == 2)
        #expect(rows[0]["account_name"] as? String == "Cenva Labs")
        #expect(rows[0]["account_primary_address"] as? String == "allen@cenvalabs.com")
        #expect(rows[1]["message_pk"] as? Int64 == 10)
        #expect(rows[1]["received_at"] as? String == "2001-01-01 00:00:00")
        #expect(rows[1]["subject"] as? String == "Hello")
        #expect(rows[1]["attachment_count"] as? Int64 == 1)
    }

    @Test
    func accountsReturnsPrimaryAddressAndMessageCount() throws {
        let fixture = try Fixture()
        let broker = Broker(config: fixture.config)

        let accounts = try broker.accounts()

        #expect(accounts.count == 2)
        #expect(accounts[0]["account_pk"] as? Int64 == 1)
        #expect(accounts[0]["account_name"] as? String == "Bluestone")
        #expect(accounts[0]["profile_name"] as? String == "Work")
        #expect(accounts[0]["primary_address"] as? String == "anikka@bluestonehealth.com")
        #expect(accounts[0]["message_count"] as? Int64 == 1)
    }

    @Test
    func recentFiltersByAccountPKAndName() throws {
        let fixture = try Fixture()
        let broker = Broker(config: fixture.config)

        let byPK = try broker.recent(limit: 5, accountFilter: AccountFilter(accountPK: 1))
        let byName = try broker.recent(limit: 5, accountFilter: AccountFilter(account: "cenva labs"))

        #expect(byPK.map { $0["message_pk"] as? Int64 } == [10])
        #expect(byName.map { $0["message_pk"] as? Int64 } == [11])
    }

    @Test
    func searchFiltersByAddress() throws {
        let fixture = try Fixture()
        let broker = Broker(config: fixture.config)

        let rows = try broker.search(query: "Hello", limit: 5, accountFilter: AccountFilter(address: "ALLEN@CENVALABS.COM"))

        #expect(rows.map { $0["message_pk"] as? Int64 } == [11])
    }

    @Test
    func ambiguousAccountFilterReturnsInvalidParams() throws {
        let fixture = try Fixture(includeDuplicateAccountName: true)
        let broker = Broker(config: fixture.config)

        let line = broker.handleLine(#"{"id":"1","method":"recent","params":{"account":"Bluestone"}}"#)
        let data = try #require(line.data(using: .utf8))
        let response = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(response["ok"] as? Bool == false)
        let error = try #require(response["error"] as? [String: Any])
        #expect(error["code"] as? String == "invalid_params")
    }

    @Test
    func versionReturnsProtocolAndAppVersion() throws {
        let fixture = try Fixture()
        let broker = Broker(config: fixture.config)

        let version = try broker.version()

        #expect(version["protocol_version"] as? Int == 1)
        #expect(version["broker_name"] as? String == "Mimestream Local Broker")
    }

    @Test
    func helpReturnsBrokerDocumentation() throws {
        let fixture = try Fixture()
        let broker = Broker(config: fixture.config)

        let help = broker.help()

        #expect(help["protocol_version"] as? Int == 1)
        let methods = try #require(help["methods"] as? [String])
        #expect(methods.contains("recent"))
        #expect(methods.contains("accounts"))
    }

    @Test
    func methodsReturnsDocumentedAPISurface() throws {
        let fixture = try Fixture()
        let broker = Broker(config: fixture.config)

        let docs = broker.methods()
        let search = try #require(docs.first { $0["method"] as? String == "search" })
        let params = try #require(search["params"] as? [[String: Any]])

        #expect(params.contains { $0["name"] as? String == "q" && $0["required"] as? Bool == true })
        #expect(docs.contains { $0["method"] as? String == "copy_attachment" })
    }

    @Test
    func messageIncludesBodyAndAttachments() throws {
        let fixture = try Fixture()
        let broker = Broker(config: fixture.config)

        let message = try broker.message(messagePK: 10)

        #expect(message["message_pk"] as? Int64 == 10)
        #expect(message["body_text"] as? String == "Hello")
        let attachments = try #require(message["attachments"] as? [[String: Any]])
        #expect(attachments[0]["attachment_pk"] as? Int64 == 40)
        #expect(attachments[0]["local_path_exists"] as? Bool == true)
    }

    @Test
    func copyAttachmentCopiesOnlyResolvedDownloadedFile() throws {
        let fixture = try Fixture()
        let broker = Broker(config: fixture.config)

        let copied = try broker.copyAttachment(attachmentPK: 40, requestID: "test-request")

        let copiedPath = try #require(copied["copied_path"] as? String)
        #expect(FileManager.default.isReadableFile(atPath: copiedPath))
        #expect(try String(contentsOfFile: copiedPath, encoding: .utf8) == "hello")
    }

    @Test
    func requestProtocolReturnsStructuredErrors() throws {
        let fixture = try Fixture()
        let broker = Broker(config: fixture.config)

        let line = broker.handleLine(#"{"id":"1","method":"recent","params":{"limit":101}}"#)
        let data = try #require(line.data(using: .utf8))
        let response = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(response["ok"] as? Bool == false)
        let error = try #require(response["error"] as? [String: Any])
        #expect(error["code"] as? String == "invalid_params")
    }
}

private struct Fixture {
    let root: URL
    let dbPath: URL
    let attachmentsDir: URL
    let exportsDir: URL
    let config: BrokerConfig

    init() throws {
        try self.init(includeDuplicateAccountName: false)
    }

    init(includeDuplicateAccountName: Bool) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mimestream-broker-test-\(UUID().uuidString)", isDirectory: true)
        dbPath = root.appendingPathComponent("Mimestream.sqlite")
        attachmentsDir = root.appendingPathComponent("Attachments", isDirectory: true)
        exportsDir = root.appendingPathComponent("exports", isDirectory: true)
        try FileManager.default.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: exportsDir, withIntermediateDirectories: true)
        try Self.buildDatabase(at: dbPath, includeDuplicateAccountName: includeDuplicateAccountName)
        let attachment = attachmentsDir
            .appendingPathComponent("p40", isDirectory: true)
            .appendingPathComponent("note.txt")
        try FileManager.default.createDirectory(at: attachment.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "hello".write(to: attachment, atomically: true, encoding: .utf8)
        config = BrokerConfig(dbPath: dbPath.path, attachmentsDir: attachmentsDir.path, exportsDir: exportsDir.path)
    }

    private static func buildDatabase(at url: URL, includeDuplicateAccountName: Bool) throws {
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK else {
            throw FixtureError.sqlite("open fixture")
        }
        defer { sqlite3_close(db) }

        let sql = """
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
            ZUSERID varchar,
            ZISDISABLED integer,
            ZDISPLAYORDER integer
        );
        create table ZPROFILE (
            Z_PK integer primary key,
            ZNAME varchar
        );
        create table ZIDENTITY (
            Z_PK integer primary key,
            ZACCOUNT integer,
            ZADDRESS varchar,
            ZPRIMARY integer,
            ZDISPLAYNAME varchar
        );
        create table ZMAILBOX (
            Z_PK integer primary key,
            ZACCOUNT integer,
            ZROLE varchar,
            ZSERVERID varchar,
            ZNAME varchar
        );
        insert into ZMESSAGE
        (Z_PK, ZCONTENT, ZACCOUNT, ZTHREAD, ZDATERECEIVED, ZDATESENT, ZFROMHEADER, ZSUBJECT, ZSNIPPET, ZSERVERID, ZHASATTACHMENT)
        values (10, 20, 1, 30, 0, 10, 'Sender <sender@example.com>', 'Hello', 'Short snippet', 'server-10', 1);
        insert into ZMESSAGE
        (Z_PK, ZCONTENT, ZACCOUNT, ZTHREAD, ZDATERECEIVED, ZDATESENT, ZFROMHEADER, ZSUBJECT, ZSNIPPET, ZSERVERID, ZHASATTACHMENT)
        values (11, 21, 2, 31, 100, 110, 'Other <other@example.com>', 'Hello Cenva', 'Other snippet', 'server-11', 0);
        insert into ZMESSAGECONTENT
        (Z_PK, ZMESSAGE, ZBODYHTML, ZBODYTEXT, ZTO, ZCC, ZBCC, ZSENDER, ZMESSAGEID, ZINREPLYTO, ZREFERENCES)
        values (20, 10, '<p>Hello</p>', 'Hello', 'you@example.com', null, null, 'sender@example.com', '<m1@example.com>', null, null);
        insert into ZMESSAGECONTENT
        (Z_PK, ZMESSAGE, ZBODYHTML, ZBODYTEXT, ZTO, ZCC, ZBCC, ZSENDER, ZMESSAGEID, ZINREPLYTO, ZREFERENCES)
        values (21, 11, '<p>Hello Cenva</p>', 'Hello Cenva', 'you@example.com', null, null, 'other@example.com', '<m2@example.com>', null, null);
        insert into ZATTACHMENT
        (Z_PK, ZCONTENT, ZDOWNLOADED, ZINLINE, ZSIZE, ZFILENAME, ZMIMETYPE, ZSERVERID)
        values (40, 20, 1, 0, 5, 'note.txt', 'text/plain', 'att-40');
        insert into ZPROFILE (Z_PK, ZNAME) values (1, 'Work');
        insert into ZACCOUNT (Z_PK, ZPROFILE, ZNAME, ZUSERID, ZISDISABLED, ZDISPLAYORDER) values (1, 1, 'Bluestone', 'u1', 0, 1);
        insert into ZACCOUNT (Z_PK, ZPROFILE, ZNAME, ZUSERID, ZISDISABLED, ZDISPLAYORDER) values (2, 1, 'Cenva Labs', 'u2', 0, 2);
        insert into ZIDENTITY (Z_PK, ZACCOUNT, ZADDRESS, ZPRIMARY, ZDISPLAYNAME) values (1, 1, 'anikka@bluestonehealth.com', 1, 'Allen');
        insert into ZIDENTITY (Z_PK, ZACCOUNT, ZADDRESS, ZPRIMARY, ZDISPLAYNAME) values (2, 2, 'allen@cenvalabs.com', 1, 'Allen');
        insert into ZIDENTITY (Z_PK, ZACCOUNT, ZADDRESS, ZPRIMARY, ZDISPLAYNAME) values (3, 2, 'alias@cenvalabs.com', 0, 'Allen Alias');
        """
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw FixtureError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        if includeDuplicateAccountName {
            guard sqlite3_exec(db, "insert into ZACCOUNT (Z_PK, ZPROFILE, ZNAME, ZUSERID, ZISDISABLED, ZDISPLAYORDER) values (3, 1, 'Bluestone', 'u3', 0, 3);", nil, nil, nil) == SQLITE_OK else {
                throw FixtureError.sqlite(String(cString: sqlite3_errmsg(db)))
            }
        }
    }
}

private enum FixtureError: Error {
    case sqlite(String)
}
