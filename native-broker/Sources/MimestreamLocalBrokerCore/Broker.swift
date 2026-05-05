import Foundation
import SQLite3

public struct BrokerConfig: Sendable {
    public let dbPath: String
    public let attachmentsDir: String
    public let exportsDir: String

    public init(dbPath: String, attachmentsDir: String, exportsDir: String) {
        self.dbPath = NSString(string: dbPath).expandingTildeInPath
        self.attachmentsDir = NSString(string: attachmentsDir).expandingTildeInPath
        self.exportsDir = NSString(string: exportsDir).expandingTildeInPath
    }

    public static func defaults(home: String = NSHomeDirectory()) -> BrokerConfig {
        let base = "\(home)/Library/Containers/com.mimestream.Mimestream/Data/Library/Application Support/Mimestream"
        return BrokerConfig(
            dbPath: "\(base)/Mimestream.sqlite",
            attachmentsDir: "\(base)/Attachments",
            exportsDir: "\(home)/Library/Application Support/mimestream-local/exports"
        )
    }
}

public enum BrokerError: Error {
    case invalidJSON
    case invalidRequest(String)
    case invalidParams(String)
    case methodNotFound(String)
    case sqlite(String)
    case notFound(String)
    case fileSystem(String)
}

public struct AccountFilter: Sendable {
    public let accountPK: Int?
    public let account: String?
    public let address: String?

    public init(accountPK: Int? = nil, account: String? = nil, address: String? = nil) {
        self.accountPK = accountPK
        self.account = account
        self.address = address
    }

    var isEmpty: Bool {
        accountPK == nil && account == nil && address == nil
    }
}

extension BrokerError {
    var code: String {
        switch self {
        case .invalidJSON: "invalid_json"
        case .invalidRequest: "invalid_request"
        case .invalidParams: "invalid_params"
        case .methodNotFound: "method_not_found"
        case .sqlite: "sqlite_error"
        case .notFound: "not_found"
        case .fileSystem: "file_system_error"
        }
    }

    var message: String {
        switch self {
        case .invalidJSON:
            "Request was not valid JSON."
        case .invalidRequest(let message),
             .invalidParams(let message),
             .sqlite(let message),
             .notFound(let message),
             .fileSystem(let message):
            message
        case .methodNotFound(let method):
            "Unsupported method: \(method)"
        }
    }
}

public final class Broker {
    private let config: BrokerConfig
    private let fileManager: FileManager

    public init(config: BrokerConfig, fileManager: FileManager = .default) {
        self.config = config
        self.fileManager = fileManager
    }

    public func handleLine(_ line: String) -> String {
        let response: [String: Any]
        do {
            response = try handleRequest(line)
        } catch let error as BrokerError {
            response = errorResponse(id: nil, error: error)
        } catch {
            response = errorResponse(id: nil, error: .invalidRequest(String(describing: error)))
        }
        return jsonLine(response)
    }

    public func handleRequest(_ line: String) throws -> [String: Any] {
        guard let data = line.data(using: .utf8),
              let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BrokerError.invalidJSON
        }

        let id = decoded["id"] as? String
        guard let method = decoded["method"] as? String, !method.isEmpty else {
            return errorResponse(id: id, error: .invalidRequest("Request must include a non-empty string method."))
        }
        let params = decoded["params"] as? [String: Any] ?? [:]

        do {
            let result = try dispatch(method: method, params: params)
            return [
                "id": id ?? NSNull(),
                "ok": true,
                "result": result,
            ]
        } catch let error as BrokerError {
            return errorResponse(id: id, error: error)
        } catch {
            return errorResponse(id: id, error: .invalidRequest(String(describing: error)))
        }
    }

    public func dispatch(method: String, params: [String: Any]) throws -> Any {
        switch method {
        case "help":
            return help()
        case "methods":
            return methods()
        case "version":
            return try version()
        case "doctor":
            return try doctor()
        case "accounts":
            return try accounts()
        case "recent":
            return try recent(limit: boundedLimit(params["limit"]), accountFilter: accountFilter(from: params))
        case "search":
            guard let query = params["q"] as? String, !query.isEmpty else {
                throw BrokerError.invalidParams("search requires params.q.")
            }
            return try search(query: query, limit: boundedLimit(params["limit"]), accountFilter: accountFilter(from: params))
        case "message":
            return try message(messagePK: requiredInt(params["message_pk"], name: "message_pk"))
        case "attachments":
            return try attachments(messagePK: requiredInt(params["message_pk"], name: "message_pk"))
        case "downloaded_attachments":
            return try downloadedAttachments(limit: boundedLimit(params["limit"]), accountFilter: accountFilter(from: params))
        case "schema_contract":
            return try schemaContract()
        case "copy_attachment":
            return try copyAttachment(
                attachmentPK: requiredInt(params["attachment_pk"], name: "attachment_pk"),
                requestID: params["request_id"] as? String
            )
        default:
            throw BrokerError.methodNotFound(method)
        }
    }

    public func version() throws -> [String: Any] {
        [
            "broker_name": "Mimestream Local Broker",
            "protocol_version": 1,
            "app_version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0",
            "bundle_identifier": Bundle.main.bundleIdentifier ?? "com.allennikka.mimestream-local-broker",
        ]
    }

    public func help() -> [String: Any] {
        [
            "broker_name": "Mimestream Local Broker",
            "protocol_version": 1,
            "description": "Read-only Unix socket API for local Mimestream message metadata, message bodies, and downloaded attachments.",
            "transport": [
                "type": "unix_socket",
                "default_socket": "~/Library/Application Support/mimestream-local/broker.sock",
                "request": #"{"id":"...","method":"recent","params":{"limit":20}}"#,
                "success": #"{"id":"...","ok":true,"result":...}"#,
                "error": #"{"id":"...","ok":false,"error":{"code":"...","message":"..."}}"#,
            ],
            "safety": [
                "SQLite is opened read-only.",
                "No raw SQL endpoint is exposed.",
                "No arbitrary filesystem path endpoint is exposed.",
                "Attachment access is by attachment_pk only.",
                "List limits default to 20 and are capped at 100.",
            ],
            "methods": methods().map { $0["method"] as? String ?? "" },
        ]
    }

    public func methods() -> [[String: Any]] {
        [
            methodDoc("help", "Describe the broker, transport, safety rules, and available methods."),
            methodDoc("methods", "Return machine-readable documentation for the broker API."),
            methodDoc("version", "Return broker app version and protocol version."),
            methodDoc("doctor", "Validate broker access to Mimestream data, schema, and attachment path contract."),
            methodDoc("accounts", "List connected Mimestream accounts with primary address, aliases, and message count."),
            methodDoc(
                "recent",
                "List recent messages across all accounts or one resolved account.",
                params: [
                    paramDoc("limit", "integer", required: false, description: "Maximum rows to return. Default 20, max 100."),
                    paramDoc("account_pk", "integer", required: false, description: "Exact ZACCOUNT.Z_PK filter. Takes precedence over name/address filters."),
                    paramDoc("account", "string", required: false, description: "Case-insensitive exact ZACCOUNT.ZNAME filter."),
                    paramDoc("address", "string", required: false, description: "Case-insensitive exact ZIDENTITY.ZADDRESS filter."),
                ]
            ),
            methodDoc(
                "search",
                "Search cached message subject, snippet, sender, text body, and HTML body.",
                params: [
                    paramDoc("q", "string", required: true, description: "Search string."),
                    paramDoc("limit", "integer", required: false, description: "Maximum rows to return. Default 20, max 100."),
                    paramDoc("account_pk", "integer", required: false, description: "Exact ZACCOUNT.Z_PK filter. Takes precedence over name/address filters."),
                    paramDoc("account", "string", required: false, description: "Case-insensitive exact ZACCOUNT.ZNAME filter."),
                    paramDoc("address", "string", required: false, description: "Case-insensitive exact ZIDENTITY.ZADDRESS filter."),
                ]
            ),
            methodDoc(
                "message",
                "Fetch one message by local message primary key.",
                params: [paramDoc("message_pk", "integer", required: true, description: "ZMESSAGE.Z_PK.")]
            ),
            methodDoc(
                "attachments",
                "List attachments for one message.",
                params: [paramDoc("message_pk", "integer", required: true, description: "ZMESSAGE.Z_PK.")]
            ),
            methodDoc(
                "downloaded_attachments",
                "List downloaded local attachments across all accounts or one resolved account.",
                params: [
                    paramDoc("limit", "integer", required: false, description: "Maximum rows to return. Default 20, max 100."),
                    paramDoc("account_pk", "integer", required: false, description: "Exact ZACCOUNT.Z_PK filter. Takes precedence over name/address filters."),
                    paramDoc("account", "string", required: false, description: "Case-insensitive exact ZACCOUNT.ZNAME filter."),
                    paramDoc("address", "string", required: false, description: "Case-insensitive exact ZIDENTITY.ZADDRESS filter."),
                ]
            ),
            methodDoc("schema_contract", "Return schema details and known join/path contracts for debugging Mimestream changes."),
            methodDoc(
                "copy_attachment",
                "Copy one DB-resolved downloaded attachment into broker export storage.",
                params: [
                    paramDoc("attachment_pk", "integer", required: true, description: "ZATTACHMENT.Z_PK."),
                    paramDoc("request_id", "string", required: false, description: "Optional export subdirectory name. Defaults to the request id."),
                ]
            ),
        ]
    }

    public func doctor() throws -> [String: Any] {
        var errors: [String] = []
        var warnings: [String] = []
        let dbExists = fileManager.isReadableFile(atPath: config.dbPath)
        let attachmentsExists = fileManager.fileExists(atPath: config.attachmentsDir)

        if !dbExists {
            errors.append("Database not found or not readable: \(config.dbPath)")
        }
        if !attachmentsExists {
            warnings.append("Attachments directory not found: \(config.attachmentsDir)")
        }

        var schema: [String: Any] = [
            "required_tables_ok": false,
            "required_columns_ok": false,
            "missing_tables": [],
            "missing_columns": [:],
        ]
        var countResult: [String: Any] = [:]
        var attachmentContract: [String: Any] = [
            "checked": false,
            "sample_path": NSNull(),
            "sample_path_exists": NSNull(),
        ]
        var dbReadable = false

        if errors.isEmpty {
            do {
                let db = try SQLiteDatabase(path: config.dbPath)
                defer { db.close() }
                dbReadable = true
                let validation = try validateSchema(db: db)
                schema = validation
                if validation["required_tables_ok"] as? Bool == true {
                    countResult = try counts(db: db)
                }
                if validation["required_columns_ok"] as? Bool == true {
                    attachmentContract = try verifyAttachmentContract(db: db, errors: &errors, warnings: &warnings)
                }
            } catch let error as BrokerError {
                errors.append(error.message)
            }
        }

        let ok = errors.isEmpty
            && (schema["required_tables_ok"] as? Bool == true)
            && (schema["required_columns_ok"] as? Bool == true)

        return [
            "ok": ok,
            "paths": [
                "db": config.dbPath,
                "db_exists": dbExists,
                "db_readable": dbReadable,
                "attachments": config.attachmentsDir,
                "attachments_exists": attachmentsExists,
            ],
            "counts": countResult,
            "schema": schema,
            "attachment_contract": attachmentContract,
            "errors": errors,
            "warnings": warnings,
        ]
    }

    public func accounts() throws -> [[String: Any]] {
        let sql = """
            select
              a.Z_PK as account_pk,
              a.ZNAME as account_name,
              p.ZNAME as profile_name,
              (
                select i2.ZADDRESS
                from ZIDENTITY i2
                where i2.ZACCOUNT = a.Z_PK
                order by i2.ZPRIMARY desc, i2.Z_PK
                limit 1
              ) as primary_address,
              (
                select group_concat(i3.ZADDRESS)
                from ZIDENTITY i3
                where i3.ZACCOUNT = a.Z_PK
              ) as addresses,
              a.ZISDISABLED as disabled,
              count(distinct m.Z_PK) as message_count
            from ZACCOUNT a
            left join ZPROFILE p on p.Z_PK = a.ZPROFILE
            left join ZMESSAGE m on m.ZACCOUNT = a.Z_PK
            group by a.Z_PK
            order by a.ZDISPLAYORDER, a.Z_PK
            """
        let db = try SQLiteDatabase(path: config.dbPath)
        defer { db.close() }
        return try db.query(sql).map { row in
            var result = row
            let addresses = (row["addresses"] as? String)?
                .split(separator: ",")
                .map(String.init) ?? []
            result["addresses"] = addresses
            return result
        }
    }

    public func recent(limit: Int, accountFilter: AccountFilter = AccountFilter()) throws -> [[String: Any]] {
        let db = try SQLiteDatabase(path: config.dbPath)
        defer { db.close() }
        let resolvedAccount = try resolveAccountPK(db: db, filter: accountFilter)
        let accountClause = resolvedAccount == nil ? "" : "where m.ZACCOUNT = ?"
        let sql = """
            select
              m.Z_PK as message_pk,
              datetime(m.ZDATERECEIVED + 978307200, 'unixepoch') as received_at,
              m.ZACCOUNT as account_pk,
              acc.ZNAME as account_name,
              (
                select i2.ZADDRESS
                from ZIDENTITY i2
                where i2.ZACCOUNT = m.ZACCOUNT
                order by i2.ZPRIMARY desc, i2.Z_PK
                limit 1
              ) as account_primary_address,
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
            left join ZACCOUNT acc on acc.Z_PK = m.ZACCOUNT
            \(accountClause)
            group by m.Z_PK
            order by m.ZDATERECEIVED desc
            limit ?
            """
        var values: [SQLiteValue] = []
        if let resolvedAccount {
            values.append(.int(resolvedAccount))
        }
        values.append(.int(limit))
        return try db.query(sql, values)
    }

    public func search(query: String, limit: Int, accountFilter: AccountFilter = AccountFilter()) throws -> [[String: Any]] {
        let db = try SQLiteDatabase(path: config.dbPath)
        defer { db.close() }
        let resolvedAccount = try resolveAccountPK(db: db, filter: accountFilter)
        let pattern = "%\(query)%"
        let accountClause = resolvedAccount == nil ? "" : "and m.ZACCOUNT = ?"
        let sql = """
            select
              m.Z_PK as message_pk,
              datetime(m.ZDATERECEIVED + 978307200, 'unixepoch') as received_at,
              m.ZACCOUNT as account_pk,
              acc.ZNAME as account_name,
              (
                select i2.ZADDRESS
                from ZIDENTITY i2
                where i2.ZACCOUNT = m.ZACCOUNT
                order by i2.ZPRIMARY desc, i2.Z_PK
                limit 1
              ) as account_primary_address,
              m.ZFROMHEADER as from_header,
              c.ZTO as to_header,
              m.ZSUBJECT as subject,
              m.ZSNIPPET as snippet,
              m.ZHASATTACHMENT as has_attachment
            from ZMESSAGE m
            join ZMESSAGECONTENT c on c.Z_PK = m.ZCONTENT
            left join ZACCOUNT acc on acc.Z_PK = m.ZACCOUNT
            where (
                m.ZSUBJECT like ?
                or m.ZSNIPPET like ?
                or c.ZBODYTEXT like ?
                or c.ZBODYHTML like ?
                or m.ZFROMHEADER like ?
            )
            \(accountClause)
            order by m.ZDATERECEIVED desc
            limit ?
            """
        var values: [SQLiteValue] = [.text(pattern), .text(pattern), .text(pattern), .text(pattern), .text(pattern)]
        if let resolvedAccount {
            values.append(.int(resolvedAccount))
        }
        values.append(.int(limit))
        return try db.query(sql, values)
    }

    public func message(messagePK: Int) throws -> [String: Any] {
        let sql = """
            select
              m.Z_PK as message_pk,
              datetime(m.ZDATERECEIVED + 978307200, 'unixepoch') as received_at,
              datetime(m.ZDATESENT + 978307200, 'unixepoch') as sent_at,
              m.ZACCOUNT as account_pk,
              acc.ZNAME as account_name,
              (
                select i2.ZADDRESS
                from ZIDENTITY i2
                where i2.ZACCOUNT = m.ZACCOUNT
                order by i2.ZPRIMARY desc, i2.Z_PK
                limit 1
              ) as account_primary_address,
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
            left join ZACCOUNT acc on acc.Z_PK = m.ZACCOUNT
            where m.Z_PK = ?
            """
        let db = try SQLiteDatabase(path: config.dbPath)
        defer { db.close() }
        guard var row = try db.query(sql, [.int(messagePK)]).first else {
            throw BrokerError.notFound("No message found for message_pk=\(messagePK).")
        }
        row["attachments"] = try attachments(messagePK: messagePK)
        return row
    }

    public func attachments(messagePK: Int) throws -> [[String: Any]] {
        let sql = """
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
        let db = try SQLiteDatabase(path: config.dbPath)
        defer { db.close() }
        return try db.query(sql, [.int(messagePK)]).map(addAttachmentPathFields)
    }

    public func downloadedAttachments(limit: Int, accountFilter: AccountFilter = AccountFilter()) throws -> [[String: Any]] {
        let db = try SQLiteDatabase(path: config.dbPath)
        defer { db.close() }
        let resolvedAccount = try resolveAccountPK(db: db, filter: accountFilter)
        let accountClause = resolvedAccount == nil ? "" : "and m.ZACCOUNT = ?"
        let sql = """
            select
              a.Z_PK as attachment_pk,
              a.ZCONTENT as content_pk,
              a.ZFILENAME as filename,
              a.ZMIMETYPE as mime_type,
              a.ZSIZE as size_bytes,
              a.ZINLINE as inline_flag,
              a.ZDOWNLOADED as downloaded,
              a.ZSERVERID as server_id,
              m.ZACCOUNT as account_pk,
              acc.ZNAME as account_name,
              (
                select i2.ZADDRESS
                from ZIDENTITY i2
                where i2.ZACCOUNT = m.ZACCOUNT
                order by i2.ZPRIMARY desc, i2.Z_PK
                limit 1
              ) as account_primary_address
            from ZATTACHMENT a
            join ZMESSAGECONTENT c on c.Z_PK = a.ZCONTENT
            join ZMESSAGE m on m.ZCONTENT = c.Z_PK
            left join ZACCOUNT acc on acc.Z_PK = m.ZACCOUNT
            where a.ZDOWNLOADED = 1
              and a.ZFILENAME is not null
              \(accountClause)
            order by a.Z_PK desc
            limit ?
            """
        var values: [SQLiteValue] = []
        if let resolvedAccount {
            values.append(.int(resolvedAccount))
        }
        values.append(.int(limit))
        return try db.query(sql, values).map(addAttachmentPathFields)
    }

    public func schemaContract() throws -> [String: Any] {
        let db = try SQLiteDatabase(path: config.dbPath)
        defer { db.close() }
        let tableRows = try db.query("select name from sqlite_master where type='table' order by name")
        var tables: [String: Any] = [:]
        for row in tableRows {
            guard let table = row["name"] as? String else { continue }
            tables[table] = try db.query("pragma table_info(\(table))").compactMap { $0["name"] as? String }
        }
        return [
            "db_path": config.dbPath,
            "attachments_dir": config.attachmentsDir,
            "tables": tables,
            "joins": [
                "message_content": "ZMESSAGE.ZCONTENT = ZMESSAGECONTENT.Z_PK",
                "content_attachments": "ZATTACHMENT.ZCONTENT = ZMESSAGECONTENT.Z_PK",
            ],
            "attachment_path": "Attachments/p{ZATTACHMENT.Z_PK}/{ZATTACHMENT.ZFILENAME}",
            "timestamp_epoch": "Core Data absolute time; add 978307200 for Unix time",
        ]
    }

    public func copyAttachment(attachmentPK: Int, requestID: String?) throws -> [String: Any] {
        let db = try SQLiteDatabase(path: config.dbPath)
        defer { db.close() }
        let rows = try db.query(
            """
            select
              Z_PK as attachment_pk,
              ZFILENAME as filename,
              ZMIMETYPE as mime_type,
              ZSIZE as size_bytes,
              ZDOWNLOADED as downloaded
            from ZATTACHMENT
            where Z_PK = ?
            """,
            [.int(attachmentPK)]
        )
        guard var row = rows.first else {
            throw BrokerError.notFound("No attachment found for attachment_pk=\(attachmentPK).")
        }
        guard (row["downloaded"] as? Int64) == 1 else {
            throw BrokerError.notFound("Attachment \(attachmentPK) is not downloaded locally.")
        }
        guard let filename = row["filename"] as? String, !filename.isEmpty else {
            throw BrokerError.notFound("Attachment \(attachmentPK) has no local filename.")
        }

        let source = URL(fileURLWithPath: attachmentPath(attachmentPK: attachmentPK, filename: filename))
        guard fileManager.isReadableFile(atPath: source.path) else {
            throw BrokerError.notFound("Downloaded attachment file did not exist: \(source.path)")
        }

        let safeRequestID = sanitizeRequestID(requestID)
        let destinationDirectory = URL(fileURLWithPath: config.exportsDir).appendingPathComponent(safeRequestID, isDirectory: true)
        try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        let destination = destinationDirectory.appendingPathComponent(filename)
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.copyItem(at: source, to: destination)
        row["source_path"] = source.path
        row["copied_path"] = destination.path
        row["request_id"] = safeRequestID
        return row
    }

    private func counts(db: SQLiteDatabase) throws -> [String: Any] {
        [
            "messages": try db.scalarInt("select count(*) from ZMESSAGE"),
            "contents": try db.scalarInt("select count(*) from ZMESSAGECONTENT"),
            "attachments": try db.scalarInt("select count(*) from ZATTACHMENT"),
            "downloaded_attachments": try db.scalarInt("select count(*) from ZATTACHMENT where ZDOWNLOADED = 1"),
            "html_bodies": try db.scalarInt("select count(*) from ZMESSAGECONTENT where length(ifnull(ZBODYHTML, '')) > 0"),
            "text_bodies": try db.scalarInt("select count(*) from ZMESSAGECONTENT where length(ifnull(ZBODYTEXT, '')) > 0"),
        ]
    }

    private func verifyAttachmentContract(db: SQLiteDatabase, errors: inout [String], warnings: inout [String]) throws -> [String: Any] {
        let rows = try db.query(
            """
            select Z_PK as attachment_pk, ZFILENAME as filename
            from ZATTACHMENT
            where ZDOWNLOADED = 1
              and ZFILENAME is not null
            order by Z_PK desc
            limit 1
            """
        )
        guard let row = rows.first else {
            warnings.append("No downloaded attachment rows available to verify attachment path contract.")
            return ["checked": true, "sample_path": NSNull(), "sample_path_exists": NSNull()]
        }
        let path = attachmentPath(attachmentPK: Int(row["attachment_pk"] as? Int64 ?? 0), filename: row["filename"] as? String ?? "")
        let exists = fileManager.isReadableFile(atPath: path)
        if !exists {
            errors.append("Downloaded attachment path did not exist: \(path)")
        }
        return ["checked": true, "sample_path": path, "sample_path_exists": exists]
    }

    private func validateSchema(db: SQLiteDatabase) throws -> [String: Any] {
        let actualTables = Set(try db.query("select name from sqlite_master where type='table'").compactMap { $0["name"] as? String })
        let requiredTables = Set(requiredColumns.keys)
        let missingTables = Array(requiredTables.subtracting(actualTables)).sorted()
        var missingColumns: [String: Any] = [:]
        for (table, required) in requiredColumns where actualTables.contains(table) {
            let actual = Set(try db.query("pragma table_info(\(table))").compactMap { $0["name"] as? String })
            let missing = Array(Set(required).subtracting(actual)).sorted()
            if !missing.isEmpty {
                missingColumns[table] = missing
            }
        }
        return [
            "required_tables_ok": missingTables.isEmpty,
            "required_columns_ok": missingColumns.isEmpty,
            "missing_tables": missingTables,
            "missing_columns": missingColumns,
        ]
    }

    private func resolveAccountPK(db: SQLiteDatabase, filter: AccountFilter) throws -> Int? {
        if let accountPK = filter.accountPK {
            let rows = try db.query("select Z_PK from ZACCOUNT where Z_PK = ?", [.int(accountPK)])
            guard rows.count == 1 else {
                throw BrokerError.invalidParams("No account found for account_pk=\(accountPK).")
            }
            return accountPK
        }
        if let account = filter.account, !account.isEmpty {
            let rows = try db.query("select Z_PK from ZACCOUNT where lower(ZNAME) = lower(?)", [.text(account)])
            return try exactlyOneAccount(rows, description: "account=\(account)")
        }
        if let address = filter.address, !address.isEmpty {
            let rows = try db.query(
                """
                select distinct a.Z_PK
                from ZACCOUNT a
                join ZIDENTITY i on i.ZACCOUNT = a.Z_PK
                where lower(i.ZADDRESS) = lower(?)
                """,
                [.text(address)]
            )
            return try exactlyOneAccount(rows, description: "address=\(address)")
        }
        return nil
    }

    private func addAttachmentPathFields(_ row: [String: Any]) -> [String: Any] {
        var result = row
        let attachmentPK = Int(row["attachment_pk"] as? Int64 ?? 0)
        let filename = row["filename"] as? String
        let path = filename.map { attachmentPath(attachmentPK: attachmentPK, filename: $0) }
        result["local_path"] = path ?? NSNull()
        result["local_path_exists"] = path.map { fileManager.isReadableFile(atPath: $0) } ?? false
        return result
    }

    private func attachmentPath(attachmentPK: Int, filename: String) -> String {
        URL(fileURLWithPath: config.attachmentsDir)
            .appendingPathComponent("p\(attachmentPK)", isDirectory: true)
            .appendingPathComponent(filename)
            .path
    }
}

private func boundedLimit(_ value: Any?) throws -> Int {
    let limit: Int
    if value == nil || value is NSNull {
        limit = 20
    } else if let int = value as? Int {
        limit = int
    } else if let int64 = value as? Int64 {
        limit = Int(int64)
    } else {
        throw BrokerError.invalidParams("limit must be an integer.")
    }
    if limit < 1 || limit > 100 {
        throw BrokerError.invalidParams("limit must be between 1 and 100.")
    }
    return limit
}

private func requiredInt(_ value: Any?, name: String) throws -> Int {
    if let int = value as? Int {
        return int
    }
    if let int64 = value as? Int64 {
        return Int(int64)
    }
    throw BrokerError.invalidParams("\(name) must be an integer.")
}

private func accountFilter(from params: [String: Any]) throws -> AccountFilter {
    try AccountFilter(
        accountPK: optionalInt(params["account_pk"], name: "account_pk"),
        account: params["account"] as? String,
        address: params["address"] as? String
    )
}

private func optionalInt(_ value: Any?, name: String) throws -> Int? {
    if value == nil || value is NSNull {
        return nil
    }
    if let int = value as? Int {
        return int
    }
    if let int64 = value as? Int64 {
        return Int(int64)
    }
    throw BrokerError.invalidParams("\(name) must be an integer.")
}

private func exactlyOneAccount(_ rows: [[String: Any]], description: String) throws -> Int {
    if rows.isEmpty {
        throw BrokerError.invalidParams("No account found for \(description).")
    }
    if rows.count > 1 {
        throw BrokerError.invalidParams("Account filter was ambiguous for \(description).")
    }
    guard let accountPK = rows[0]["Z_PK"] as? Int64 else {
        throw BrokerError.invalidParams("Could not resolve account for \(description).")
    }
    return Int(accountPK)
}

private func sanitizeRequestID(_ value: String?) -> String {
    let raw = value?.isEmpty == false ? value! : UUID().uuidString
    let allowed = raw.map { character in
        character.isLetter || character.isNumber || character == "-" || character == "_" ? character : "-"
    }
    return String(allowed).prefix(80).isEmpty ? UUID().uuidString : String(String(allowed).prefix(80))
}

private func methodDoc(_ method: String, _ description: String, params: [[String: Any]] = []) -> [String: Any] {
    [
        "method": method,
        "description": description,
        "params": params,
    ]
}

private func paramDoc(_ name: String, _ type: String, required: Bool, description: String) -> [String: Any] {
    [
        "name": name,
        "type": type,
        "required": required,
        "description": description,
    ]
}

private func errorResponse(id: String?, error: BrokerError) -> [String: Any] {
    [
        "id": id ?? NSNull(),
        "ok": false,
        "error": [
            "code": error.code,
            "message": error.message,
        ],
    ]
}

private func jsonLine(_ value: [String: Any]) -> String {
    let data = try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
    return String(data: data, encoding: .utf8)! + "\n"
}

private let requiredColumns: [String: [String]] = [
    "ZMESSAGE": ["Z_PK", "ZCONTENT", "ZACCOUNT", "ZTHREAD", "ZDATERECEIVED", "ZDATESENT", "ZFROMHEADER", "ZSUBJECT", "ZSNIPPET", "ZSERVERID", "ZHASATTACHMENT"],
    "ZMESSAGECONTENT": ["Z_PK", "ZMESSAGE", "ZBODYHTML", "ZBODYTEXT", "ZTO", "ZCC", "ZBCC", "ZSENDER", "ZMESSAGEID", "ZINREPLYTO", "ZREFERENCES"],
    "ZATTACHMENT": ["Z_PK", "ZCONTENT", "ZDOWNLOADED", "ZINLINE", "ZSIZE", "ZFILENAME", "ZMIMETYPE", "ZSERVERID"],
    "ZACCOUNT": ["Z_PK", "ZPROFILE", "ZNAME", "ZUSERID"],
    "ZIDENTITY": ["Z_PK", "ZACCOUNT", "ZADDRESS", "ZPRIMARY"],
    "ZPROFILE": ["Z_PK", "ZNAME"],
    "ZMAILBOX": ["Z_PK", "ZACCOUNT", "ZROLE", "ZSERVERID", "ZNAME"],
]

final class SQLiteDatabase {
    private var db: OpaquePointer?

    init(path: String) throws {
        var components = URLComponents(url: URL(fileURLWithPath: path), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "mode", value: "ro")]
        let uri = components?.url?.absoluteString ?? "file:\(path)?mode=ro"
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI
        if sqlite3_open_v2(uri, &db, flags, nil) != SQLITE_OK {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unable to open database"
            throw BrokerError.sqlite(message)
        }
    }

    func close() {
        if db != nil {
            sqlite3_close(db)
            db = nil
        }
    }

    func scalarInt(_ sql: String) throws -> Int64 {
        guard let value = try query(sql).first?.values.first as? Int64 else {
            throw BrokerError.sqlite("Expected integer result for query: \(sql)")
        }
        return value
    }

    func query(_ sql: String, _ values: [SQLiteValue] = []) throws -> [[String: Any]] {
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK {
            throw BrokerError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case .int(let int):
                sqlite3_bind_int64(statement, position, sqlite3_int64(int))
            case .text(let text):
                sqlite3_bind_text(statement, position, text, -1, SQLITE_TRANSIENT)
            }
        }

        var rows: [[String: Any]] = []
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE {
                break
            }
            if step != SQLITE_ROW {
                throw BrokerError.sqlite(String(cString: sqlite3_errmsg(db)))
            }
            var row: [String: Any] = [:]
            for column in 0..<sqlite3_column_count(statement) {
                let name = String(cString: sqlite3_column_name(statement, column))
                switch sqlite3_column_type(statement, column) {
                case SQLITE_INTEGER:
                    row[name] = Int64(sqlite3_column_int64(statement, column))
                case SQLITE_FLOAT:
                    row[name] = sqlite3_column_double(statement, column)
                case SQLITE_TEXT:
                    row[name] = String(cString: sqlite3_column_text(statement, column))
                case SQLITE_NULL:
                    row[name] = NSNull()
                default:
                    row[name] = NSNull()
                }
            }
            rows.append(row)
        }
        return rows
    }
}

enum SQLiteValue {
    case int(Int)
    case text(String)
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
