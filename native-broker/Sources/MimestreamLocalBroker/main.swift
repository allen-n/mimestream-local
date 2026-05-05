import Foundation
import MimestreamLocalBrokerCore

let home = NSHomeDirectory()
let defaultSocketPath = "\(home)/Library/Application Support/mimestream-local/broker.sock"
let defaultConfig = BrokerConfig.defaults(home: home)

func value(after flag: String, in args: [String]) -> String? {
    guard let index = args.firstIndex(of: flag), args.indices.contains(index + 1) else {
        return nil
    }
    return args[index + 1]
}

let args = Array(CommandLine.arguments.dropFirst())
if args.contains("--help") {
    print("""
    Usage: mimestream-local-broker [--socket PATH] [--db PATH] [--attachments PATH] [--exports PATH]

    Runs a read-only Mimestream broker on a Unix domain socket.
    """)
    exit(0)
}

let config = BrokerConfig(
    dbPath: value(after: "--db", in: args) ?? ProcessInfo.processInfo.environment["MIMESTREAM_DB_PATH"] ?? defaultConfig.dbPath,
    attachmentsDir: value(after: "--attachments", in: args) ?? ProcessInfo.processInfo.environment["MIMESTREAM_ATTACHMENTS_DIR"] ?? defaultConfig.attachmentsDir,
    exportsDir: value(after: "--exports", in: args) ?? ProcessInfo.processInfo.environment["MIMESTREAM_EXPORTS_DIR"] ?? defaultConfig.exportsDir
)
let socketPath = value(after: "--socket", in: args) ?? ProcessInfo.processInfo.environment["MIMESTREAM_SOCKET_PATH"] ?? defaultSocketPath

do {
    let broker = Broker(config: config)
    let server = UnixSocketServer(socketPath: socketPath, broker: broker)
    try server.run()
} catch {
    fputs("mimestream-local-broker: \(error)\n", stderr)
    exit(1)
}
