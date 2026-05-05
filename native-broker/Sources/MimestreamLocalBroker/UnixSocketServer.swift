import Darwin
import Foundation
import MimestreamLocalBrokerCore

final class UnixSocketServer {
    private let socketPath: String
    private let broker: Broker

    init(socketPath: String, broker: Broker) {
        self.socketPath = socketPath
        self.broker = broker
    }

    func run() throws -> Never {
        let directory = URL(fileURLWithPath: socketPath).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: socketPath) {
            if isSocketActive(at: socketPath) {
                throw ServerError.message("Socket is already active: \(socketPath)")
            }
            try FileManager.default.removeItem(atPath: socketPath)
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw ServerError.posix("socket")
        }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let maxPath = MemoryLayout.size(ofValue: address.sun_path)
        guard socketPath.utf8.count < maxPath else {
            throw ServerError.message("Socket path is too long: \(socketPath)")
        }
        _ = withUnsafeMutablePointer(to: &address.sun_path.0) { pointer in
            socketPath.withCString { source in
                strncpy(pointer, source, maxPath)
            }
        }

        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0 else {
            throw ServerError.posix("bind")
        }
        chmod(socketPath, 0o600)
        guard listen(fd, 16) == 0 else {
            throw ServerError.posix("listen")
        }

        while true {
            let client = accept(fd, nil, nil)
            if client < 0 {
                continue
            }
            handle(client)
            close(client)
        }
    }

    private func handle(_ fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        let count = read(fd, &buffer, buffer.count)
        guard count > 0 else { return }
        let request = String(decoding: buffer[0..<count], as: UTF8.self)
            .trimmingCharacters(in: .newlines)
        let response = broker.handleLine(request)
        response.withCString { pointer in
            _ = write(fd, pointer, strlen(pointer))
        }
    }
}

private func isSocketActive(at path: String) -> Bool {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else {
        return false
    }
    defer { close(fd) }

    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let maxPath = MemoryLayout.size(ofValue: address.sun_path)
    guard path.utf8.count < maxPath else {
        return false
    }
    _ = withUnsafeMutablePointer(to: &address.sun_path.0) { pointer in
        path.withCString { source in
            strncpy(pointer, source, maxPath)
        }
    }
    let result = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    return result == 0
}

enum ServerError: Error, CustomStringConvertible {
    case posix(String)
    case message(String)

    var description: String {
        switch self {
        case .posix(let operation):
            return "\(operation) failed: \(String(cString: strerror(errno)))"
        case .message(let message):
            return message
        }
    }
}
