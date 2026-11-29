// mochi-hook: Claude Code hook helper for Mochi's Character Shadow Clones.
// Reads hook JSON from stdin and forwards only the small fields Mochi needs to
// `~/Library/Application Support/Mochi/clones.sock`. Any failure exits 0 with no
// output, so Claude Code's own permission flow is never changed.
// Adapted from Glance for Mac's hook helper (MIT).
import Foundation
import Darwin

signal(SIGPIPE, SIG_IGN)

func noDecision() -> Never { exit(0) }

let input = FileHandle.standardInput.readDataToEndOfFile()
guard var obj = try? JSONSerialization.jsonObject(with: input) as? [String: Any] else { noDecision() }
let event = obj["hook_event_name"] as? String ?? ""
let interesting = ["SubagentStart", "SubagentStop", "PermissionRequest", "Stop", "SessionEnd", "StopFailure"]
guard interesting.contains(event) else { noDecision() }

// File contents, tool output and transcripts never leave this process.
obj.removeValue(forKey: "tool_response")
obj.removeValue(forKey: "tool_input")
obj.removeValue(forKey: "last_assistant_message")
obj.removeValue(forKey: "agent_transcript_path")

guard var data = try? JSONSerialization.data(withJSONObject: obj) else { noDecision() }
data.append(0x0A)

let socketPath = ProcessInfo.processInfo.environment["MOCHI_CLONE_SOCKET"]
    ?? (NSHomeDirectory() + "/Library/Application Support/Mochi/clones.sock")
var st = stat()
guard lstat(socketPath, &st) == 0, (st.st_mode & S_IFMT) == S_IFSOCK, st.st_uid == getuid() else { noDecision() }

let fd = socket(AF_UNIX, SOCK_STREAM, 0)
guard fd >= 0 else { noDecision() }
var one: Int32 = 1
setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
var timeout = timeval(tv_sec: 2, tv_usec: 0)
setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

var addr = sockaddr_un()
addr.sun_family = sa_family_t(AF_UNIX)
let bytes = Array(socketPath.utf8)
guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); noDecision() }
withUnsafeMutableBytes(of: &addr.sun_path) { buf in
    buf.copyBytes(from: bytes)
    buf[bytes.count] = 0
}
let ok = withUnsafePointer(to: &addr) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
    }
}
guard ok == 0 else { close(fd); noDecision() }

let sent = data.withUnsafeBytes { raw in
    var off = 0
    while off < raw.count {
        let n = write(fd, raw.baseAddress! + off, raw.count - off)
        if n <= 0 { return false }
        off += n
    }
    return true
}
close(fd)
guard sent else { noDecision() }
exit(0)
