import AppKit
import Foundation
import HQKit

/// A Unix domain socket that only this Mac user can open. The app listens;
/// the CLI connects, sends one JSON line, and reads one JSON line back.
///   ~/Library/Application Support/HQ/agent.sock     the real app
///   <APP_STORE>.sock                                         a test run
///   APP_AGENT_SOCKET=<path>                                  any other place
nonisolated enum AgentSocket {
    /// Nothing listens on the socket: HQ isn't running.
    static let notRunning = "not running"

    static var path: String {
        let env = ProcessInfo.processInfo.environment
        if let path = env["APP_AGENT_SOCKET"], !path.isEmpty { return path }
        if let store = env["APP_STORE"], !store.isEmpty { return store + ".sock" }
        let dir = URL.applicationSupportDirectory.appending(path: "HQ", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "agent.sock").path
    }

    static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw AgentError.invalid("socket path is too long (over 103 bytes): \(path). Set APP_AGENT_SOCKET to a shorter path")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        return address
    }

    // MARK: App side

    /// Starts listening, unless another HQ answers on the socket: false then, and it keeps it. `prepare` runs first on the
    /// request's own thread, for what it reads off the main thread (the Archive), and returns what lets it go; `handle`
    /// then runs on the main actor. The socket is watched: gone, or replaced by one nobody answers on, it's bound again.
    @discardableResult
    static func listen(prepare: @escaping @Sendable (Data) -> (@Sendable () -> Void)? = { _ in nil },
                       handle: @escaping @MainActor @Sendable (Data) -> Data) -> Bool {
        // The build that runs, fixed now: `hq` compares it with its own.
        _ = (AgentVersion.atLaunch, AgentVersion.launchedAt)
        let path = self.path
        if let other = answer(on: path) {
            print("AGENT another HQ answers on \(path) (\(other)): it keeps the socket")
            return false
        }
        guard let inode = bind(path, prepare: prepare, handle: handle) else { return true }
        Thread.detachNewThread { watch(path, inode: inode, prepare: prepare, handle: handle) }
        return true
    }

    /// The version of the HQ that answers `status` on `path` within a second, if one does.
    static func answer(on path: String) -> String? {
        guard let reply = try? exchange(JSON.data(["command": "status", "args": [String: String]()]), timeout: 1, path: path),
              let object = try? JSONSerialization.jsonObject(with: reply) as? JSONObject,
              let result = object["result"] as? JSONObject else { return nil }
        return result["version"] as? String ?? "an HQ"
    }

    /// The server socket that accepts now; closed when the file is bound again, which ends its accept loop.
    nonisolated(unsafe) private static var server: Int32 = -1

    /// Binds `path` afresh and accepts on it; the bound file's inode, nil when it couldn't.
    private static func bind(_ path: String, prepare: @escaping @Sendable (Data) -> (@Sendable () -> Void)?,
                             handle: @escaping @MainActor @Sendable (Data) -> Data) -> ino_t? {
        unlink(path)
        let fresh = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fresh >= 0, var address = try? address(path) else { return nil }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fresh, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, Darwin.listen(fresh, 16) == 0 else {
            print("AGENT could not listen on \(path): \(String(cString: strerror(errno)))")
            close(fresh)
            return nil
        }
        chmod(path, 0o600)
        let old = server
        server = fresh
        if old >= 0 { close(old) }
        Thread.detachNewThread {
            while true {
                let client = accept(fresh, nil, nil)
                if client < 0 {
                    if errno == EINTR || errno == ECONNABORTED { continue }
                    return
                }
                Thread.detachNewThread { serve(client, prepare: prepare, handle: handle) }
            }
        }
        var info = stat()
        return stat(path, &info) == 0 ? info.st_ino : nil
    }

    /// Every 5 s: the socket file gone, or another in its place that nobody answers on, is bound again; one another HQ
    /// answers on stays its own, said once.
    private static func watch(_ path: String, inode: ino_t, prepare: @escaping @Sendable (Data) -> (@Sendable () -> Void)?,
                              handle: @escaping @MainActor @Sendable (Data) -> Data) {
        var inode = inode
        var told = false
        while true {
            Thread.sleep(forTimeInterval: 5)
            var info = stat()
            let present = stat(path, &info) == 0
            if present, info.st_ino == inode { told = false; continue }
            if present, let other = answer(on: path) {
                if !told { report("another HQ (\(other)) took the socket \(path); this one no longer hears hq or hooks") }
                told = true
                continue
            }
            guard let fresh = bind(path, prepare: prepare, handle: handle) else { continue }
            report("the socket \(path) was \(present ? "replaced by a dead one" : "gone"): bound again")
            inode = fresh
            told = false
        }
    }

    private static func report(_ line: String) {
        print("AGENT \(line)")
        DispatchQueue.main.async { MainActor.assumeIsolated { AppLog.write(line, to: "sessions.log") } }
    }

    private static func serve(_ client: Int32, prepare: @Sendable (Data) -> (@Sendable () -> Void)?,
                              handle: @escaping @MainActor @Sendable (Data) -> Data) {
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        let request = readLine(client)
        let done = prepare(request)
        defer { done?() }
        // `hq hook --answer`: its wait is claimed on the main thread with the reply, before any answer can come.
        let (reply, claimed) = DispatchQueue.main.sync {
            MainActor.assumeIsolated { () -> (Data, PromptWaits.Wait?) in
                let reply = handle(request)
                return (reply, PromptWaits.waitID(in: reply).flatMap { PromptWaits.shared.claim($0) })
            }
        }
        write(client, reply + Data("\n".utf8))
        // This connection, on its own thread, holds until the user answers or the wait ends.
        if let claimed {
            let answer = PromptWaits.shared.wait(claimed, client: client) {
                DispatchQueue.main.async { MainActor.assumeIsolated { AgentRouter.model?.dropPrompt(claimed.id, why: "its hook hung up") } }
            }
            if let answer { write(client, answer + Data("\n".utf8)) }
            claimed.written.signal()
        }
        close(client)
    }

    // MARK: CLI side

    /// Sends one request and returns the reply. Starts the app when it is not running, unless `launch` is false, and
    /// tries again only while nothing listens: a request the app took is never sent twice.
    static func send(_ request: Data, launch: Bool) throws -> Data {
        do {
            return try exchange(request)
        } catch let error as AgentError where error.message == notRunning {
            guard launch else { throw AgentError.unavailable("HQ is not running. Open it, or leave out --no-launch") }
        }
        try startApp()
        let end = Date.now.addingTimeInterval(launchWait)
        while Date.now < end {
            Thread.sleep(forTimeInterval: 0.2)
            do {
                return try exchange(request)
            } catch let error as AgentError where error.message == notRunning {
                continue
            }
        }
        throw AgentError.unavailable("HQ did not start listening within \(Int(launchWait)) seconds on \(path)")
    }

    /// How long `send` waits for an HQ it started to listen.
    static let launchWait: TimeInterval = 10

    /// One try, no launch, short timeouts: for `hq hook`.
    static func sendOnce(_ request: Data, timeout seconds: Int) throws -> Data {
        try exchange(request, timeout: seconds)
    }

    /// What a hook waiting on HQ got.
    enum Waited {
        /// The decision to print for Claude Code.
        case answer(Data)
        /// Nothing to print: HQ won't answer, ended the wait or crashed.
        case nothing
        /// HQ quit with the prompt held, an empty line: the next HQ takes it back.
        case handedOver
    }

    /// `hq hook --answer`: the reply within `first` seconds, then, when it says to wait, the answer with no timeout.
    static func waitForAnswer(_ request: Data, first seconds: Int) throws -> Waited {
        let client = socket(AF_UNIX, SOCK_STREAM, 0)
        guard client >= 0 else { throw AgentError.unavailable("no socket") }
        defer { close(client) }
        var address = try address(path)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(client, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { throw AgentError.unavailable(notRunning) }
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        write(client, request + Data("\n".utf8))
        var lines = LineReader(socket: client)
        guard let first = lines.next(), PromptWaits.waitID(in: first) != nil else { return .nothing }
        var forever = timeval(tv_sec: 0, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &forever, socklen_t(MemoryLayout<timeval>.size))
        guard let answer = lines.next() else { return .nothing }
        return answer.isEmpty ? .handedOver : .answer(answer)
    }

    /// Lines from a socket, keeping what came after a line for the next.
    private struct LineReader {
        let socket: Int32
        var pending = Data()

        mutating func next() -> Data? {
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while true {
                if let end = pending.firstIndex(of: UInt8(ascii: "\n")) {
                    let line = pending[pending.startIndex..<end]
                    pending = Data(pending[(end + 1)...])
                    return Data(line)
                }
                let count = read(socket, &buffer, buffer.count)
                if count <= 0 { return nil }
                pending.append(buffer, count: count)
            }
        }
    }

    private static func exchange(_ request: Data, timeout seconds: Int = 30, path: String = path) throws -> Data {
        let client = socket(AF_UNIX, SOCK_STREAM, 0)
        guard client >= 0 else { throw AgentError.unavailable("no socket") }
        defer { close(client) }
        var address = try address(path)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(client, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { throw AgentError.unavailable(notRunning) }
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        write(client, request + Data("\n".utf8))
        let reply = readLine(client)
        guard !reply.isEmpty else {
            throw AgentError.unavailable("HQ took the request but sent no answer within \(seconds) s: it may be busy. `hq status` says whether it answers")
        }
        return reply
    }

    /// Opens the app in the background, with this process's environment, so a
    /// test run (APP_STORE) starts a test copy, never the real one.
    private static func startApp() throws {
        let executable = AgentBinary.url
        let bundle = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let process = Process()
        if bundle.pathExtension == "app" {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            var arguments = ["-g", "-n", bundle.path]
            for key in ["APP_STORE", "APP_AGENT_SOCKET"] {
                if let value = ProcessInfo.processInfo.environment[key] { arguments += ["--env", "\(key)=\(value)"] }
            }
            // Only a test run (APP_STORE set) may open a second copy.
            if ProcessInfo.processInfo.environment["APP_STORE"] == nil { arguments.remove(at: 1) }
            process.arguments = arguments
        } else {
            process.executableURL = executable
            process.arguments = []
        }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw AgentError.unavailable("could not start HQ: \(error.localizedDescription)") }
    }

    // MARK: Bytes

    private static func readLine(_ socket: Int32) -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(socket, &buffer, buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
            if buffer[count - 1] == UInt8(ascii: "\n") { break }
        }
        return data
    }

    private static func write(_ socket: Int32, _ data: Data) {
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let sent = Darwin.write(socket, raw.baseAddress! + offset, raw.count - offset)
                if sent <= 0 { return }
                offset += sent
            }
        }
    }
}
