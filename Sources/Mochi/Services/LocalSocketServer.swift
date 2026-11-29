import Darwin
import Foundation

/// A JSON message from a helper. Parsed on the socket queue, then handed to the
/// main actor; the dictionary is not mutated afterwards.
struct LocalMessage: @unchecked Sendable {
    let raw: [String: Any]
}

/// One user-only Unix socket carrying one JSON object per line.
final class LocalSocketServer: @unchecked Sendable {
    static var socketDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Mochi", isDirectory: true)
    }

    private let path: String
    private let onMessage: @Sendable (LocalMessage) -> Void
    private let onDisconnect: @Sendable () -> Void
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private let queue = DispatchQueue(label: "io.github.mufeezqadri.mochi.socket")
    private var connections: [Int32: DispatchSourceRead] = [:]

    init(path: String, onMessage: @escaping @Sendable (LocalMessage) -> Void, onDisconnect: @escaping @Sendable () -> Void) {
        self.path = path
        self.onMessage = onMessage
        self.onDisconnect = onDisconnect
    }

    func start() {
        guard listenFD < 0 else { return }
        let dir = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(path)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { Darwin.close(fd); return }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.copyBytes(from: bytes)
            buf[bytes.count] = 0
        }
        let oldMask = umask(0o177)
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        umask(oldMask)
        guard ok == 0 else { Darwin.close(fd); return }
        chmod(path, 0o600)
        guard listen(fd, 4) == 0 else { Darwin.close(fd); return }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        listenFD = fd

        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        src.setEventHandler { [weak self] in self?.acceptLoop() }
        src.setCancelHandler { [fd] in Darwin.close(fd) }
        acceptSource = src
        src.resume()
    }

    func stop() {
        acceptSource?.cancel(); acceptSource = nil
        if listenFD >= 0 { Darwin.close(listenFD); listenFD = -1 }
        queue.sync {
            for (_, src) in connections { src.cancel() }
            connections.removeAll()
        }
        unlink(path)
    }

    private func acceptLoop() {
        while true {
            let cfd = accept(listenFD, nil, nil)
            if cfd < 0 { return }
            var uid: uid_t = 0, gid: gid_t = 0
            if getpeereid(cfd, &uid, &gid) != 0 || uid != getuid() { Darwin.close(cfd); continue }
            var one: Int32 = 1
            setsockopt(cfd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            _ = fcntl(cfd, F_SETFL, fcntl(cfd, F_GETFL) | O_NONBLOCK)
            let src = DispatchSource.makeReadSource(fileDescriptor: cfd, queue: queue)
            var buffer = Data()
            src.setEventHandler { [weak self] in
                var chunk = [UInt8](repeating: 0, count: 16384)
                let n = read(cfd, &chunk, chunk.count)
                if n <= 0 { self?.closeConnection(cfd); return }
                buffer.append(contentsOf: chunk[0..<n])
                while let nl = buffer.firstIndex(of: 0x0A) {
                    let line = buffer[buffer.startIndex..<nl]
                    buffer.removeSubrange(buffer.startIndex...nl)
                    guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
                    self?.onMessage(LocalMessage(raw: obj))
                }
                if buffer.count > 1_000_000 { buffer.removeAll() }
            }
            src.setCancelHandler { Darwin.close(cfd) }
            connections[cfd] = src
            src.resume()
        }
    }

    private func closeConnection(_ cfd: Int32) {
        if let src = connections.removeValue(forKey: cfd) { src.cancel() }
        onDisconnect()
    }
}
