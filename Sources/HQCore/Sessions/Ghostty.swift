import AppKit
import HQKit
import Synchronization

/// Ghostty through AppleScript (PLAN.md §2): focus the terminal a session runs in, or open a
/// tab that runs a command. HQ never owns a terminal.
/// Every script runs on one serial queue, and Ghostty has a few seconds to answer each call: a busy or hung Ghostty
/// fails the call, it never holds HQ. Call these off the main thread.
enum Ghostty {
    nonisolated static let bundleID = "com.mitchellh.ghostty"
    /// How long Ghostty has to answer an Apple event, in seconds.
    nonisolated static let timeout = 3

    enum Failure: Error, Equatable {
        /// Automation for Ghostty is off in System Settings.
        case notPermitted
        /// Ghostty didn't answer within `timeout`.
        case timedOut
        case script(String)
    }

    enum Access: Equatable {
        case allowed, denied, notAsked, notRunning
    }

    nonisolated static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// Ghostty is the app in front.
    static var inFront: Bool {
        faked ? fake.withLock { $0.front } : NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID
    }

    /// Automation permission. With `ask`, macOS shows its prompt once; that call blocks, so run it off the main thread.
    nonisolated static func access(ask: Bool = false) -> Access {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        switch AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask) {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(procNotFound): return .notRunning
        default: return .notAsked
        }
    }

    /// Brings the terminal on `tty` forward. False when no Ghostty terminal has it.
    nonisolated static func focus(tty: String) throws(Failure) -> Bool {
        guard reachable else { return false }
        let result = try run("""
        tell application id "\(bundleID)"
            set found to every terminal whose tty is "\(escape(tty))"
            if (count of found) is 0 then return false
            focus (item 1 of found)
            activate
            return true
        end tell
        """, test: NSAppleEventDescriptor(boolean: true))
        return result.booleanValue
    }

    /// A tab opened for a session: its terminal's tty, and how long its shell took to reach its prompt.
    struct Opened: Sendable {
        let tty: String
        let waited: TimeInterval
        /// False when the shell never left canonical mode within `promptWait` and the command was typed anyway.
        let atPrompt: Bool
    }

    /// Seconds a new tab's shell has to reach its prompt before its command is typed anyway.
    nonisolated static let promptWait: TimeInterval = 10

    /// A new tab in the window of the terminal on `beside` (a child session opens in its parent's window), else in the
    /// front window (or a new window), in `directory`, with `typing` typed into the shell and run once it is at its
    /// prompt, so the shell stays when the command exits. Fish drops what is typed before its line editor is up (T-1000),
    /// and never runs a pasted newline: the text is typed, then Return is pressed. `behind`: the window keeps the tab it
    /// showed and Ghostty isn't brought forward (a session started by another, T-488). Nil when Ghostty gave no tty.
    nonisolated static func newTab(in directory: String, typing: String, beside tty: String? = nil, behind: Bool = false) throws(Failure) -> Opened? {
        let front = behind ? NSWorkspace.shared.frontmostApplication : nil
        let script = behind ? behindTabScript(in: directory, beside: tty) : newTabScript(in: directory, beside: tty)
        let made = try run(script, timeout: 10)
        // Ghostty may still have taken the front: it goes back to the app that had it.
        if let front, front.bundleIdentifier != bundleID, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID {
            front.activate()
        }
        guard let tty = made.stringValue, tty.hasPrefix("/dev/") else { return nil }
        let start = Date.now
        let ready = waitForPrompt(on: tty, within: promptWait)
        let waited = Date.now.timeIntervalSince(start)
        _ = try type(typing, tty: tty)
        return Opened(tty: tty, waited: waited, atPrompt: ready)
    }

    /// Waits until the shell on `tty` reads its own input, its terminal out of canonical mode, as a line editor puts it:
    /// fish, zsh and bash alike. False after `seconds`.
    nonisolated static func waitForPrompt(on tty: String, within seconds: TimeInterval) -> Bool {
        let deadline = Date.now.addingTimeInterval(seconds)
        repeat {
            if lineEditing(tty) { return true }
            Thread.sleep(forTimeInterval: 0.05)
        } while Date.now < deadline
        return false
    }

    /// The terminal on `tty` is out of canonical mode; read without taking it as a controlling terminal.
    nonisolated static func lineEditing(_ tty: String) -> Bool {
        let fd = Darwin.open(tty, O_RDONLY | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        var mode = termios()
        guard tcgetattr(fd, &mode) == 0 else { return false }
        return mode.c_lflag & tcflag_t(ICANON) == 0
    }

    /// A tab opened behind (T-488): Ghostty's own new-tab action on a terminal of that window (its `new tab` command
    /// brings Ghostty forward), then the tab the window showed shown again.
    nonisolated static func behindTabScript(in directory: String, beside tty: String?) -> String {
        let path = (directory as NSString).expandingTildeInPath
        let window = tty.map { tty in """
                try
                    repeat with candidate in windows
                        set found to (terminals of candidate whose tty is "\(escape(tty))")
                        if (count of found) > 0 then
                            set target to contents of candidate
                            set source to item 1 of found
                            exit repeat
                        end if
                    end repeat
                end try
            """ } ?? ""
        return """
        tell application id "\(bundleID)"
            set target to missing value
            set source to missing value
            \(window)
            if target is missing value then
                if (count of windows) is 0 then
                    set made to new window with configuration {initial working directory:"\(escape(path))"}
                    set term to focused terminal of selected tab of made
                    \(waitForShell)
                    return tty of term
                end if
                set target to front window
                set source to focused terminal of selected tab of target
            end if
            set shown to selected tab of target
            set known to id of every tab of target
            perform action "new_tab" on source
            set made to missing value
            repeat 40 times
                repeat with candidate in tabs of target
                    if known does not contain (id of candidate) then set made to contents of candidate
                end repeat
                if made is not missing value then exit repeat
                delay 0.05
            end repeat
            if made is missing value then error "Ghostty opened no tab"
            set term to focused terminal of made
            select tab shown
            \(waitForShell)
            return tty of term
        end tell
        """
    }

    /// Up to 5 s for the new terminal's shell to start, so its tty is known (T-507).
    nonisolated static let waitForShell = """
        repeat 50 times
                        try
                            if (pid of term) > 0 then exit repeat
                        end try
                        delay 0.1
                    end repeat
        """

    /// The script `newTab` runs in front: Ghostty's `new tab`, then Ghostty brought forward.
    nonisolated static func newTabScript(in directory: String, beside tty: String?) -> String {
        let path = (directory as NSString).expandingTildeInPath
        // That terminal's window, when a window still has it; any failure there falls back to the front window.
        let window = tty.map { tty in """
                try
                    repeat with candidate in windows
                        if (count of (terminals of candidate whose tty is "\(escape(tty))")) > 0 then
                            set target to new tab in (contents of candidate) with configuration config
                            exit repeat
                        end if
                    end repeat
                end try
            """ } ?? ""
        return """
        tell application id "\(bundleID)"
            set config to {initial working directory:"\(escape(path))"}
            set target to missing value
            \(window)
            if target is missing value then
                if (count of windows) is 0 then
                    set made to new window with configuration config
                    set target to selected tab of made
                else
                    set target to new tab in front window with configuration config
                end if
            end if
            set term to focused terminal of target
            \(waitForShell)
            activate
            return tty of term
        end tell
        """
    }

    /// Types text and Return into the terminal on `tty` (Close Session's `/exit`); with `interrupting`, Escape first and a
    /// moment for Claude to stop its turn; with `clearing`, Control-C first, which empties Claude's input. False when no
    /// Ghostty terminal has it.
    nonisolated static func type(_ text: String, tty: String, interrupting: Bool = false, clearing: Bool = false) throws(Failure) -> Bool {
        guard reachable else { return false }
        return try run(typeScript(text, tty: tty, interrupting: interrupting, clearing: clearing), test: NSAppleEventDescriptor(boolean: true)).booleanValue
    }

    /// The script `type` runs.
    nonisolated static func typeScript(_ text: String, tty: String, interrupting: Bool, clearing: Bool) -> String {
        let escape = interrupting ? "send key \"escape\" to (item 1 of found)\n    delay 0.5\n    " : ""
        let clear = clearing ? "send key \"c\" modifiers \"control\" to (item 1 of found)\n    delay 0.2\n    " : ""
        return """
        tell application id "\(bundleID)"
            set found to every terminal whose tty is "\(Self.escape(tty))"
            if (count of found) is 0 then return false
            \(escape)\(clear)input text "\(Self.escape(text))" to (item 1 of found)
            send key "enter" to (item 1 of found)
            return true
        end tell
        """
    }

    /// A key in the terminal on `tty`, without Return: an answer to Claude's question when /exit would stop background work.
    enum Key: Sendable { case text(String), escape }

    nonisolated static func press(_ key: Key, tty: String) throws(Failure) -> Bool {
        guard reachable else { return false }
        let send = switch key {
        case .text(let text): "input text \"\(escape(text))\" to (item 1 of found)"
        case .escape: "send key \"escape\" to (item 1 of found)"
        }
        return try run("""
        tell application id "\(bundleID)"
            set found to every terminal whose tty is "\(escape(tty))"
            if (count of found) is 0 then return false
            \(send)
            return true
        end tell
        """, test: NSAppleEventDescriptor(boolean: true)).booleanValue
    }

    /// Closes the terminal on `tty`: its tab goes with it when it was the tab's only one. False when no Ghostty terminal has it.
    nonisolated static func close(tty: String) throws(Failure) -> Bool {
        guard reachable else { return false }
        return try run("""
        tell application id "\(bundleID)"
            set found to every terminal whose tty is "\(escape(tty))"
            if (count of found) is 0 then return false
            close (item 1 of found)
            return true
        end tell
        """, test: NSAppleEventDescriptor(boolean: true)).booleanValue
    }

    /// Every terminal's tty and title.
    nonisolated static func terminals() throws(Failure) -> [BackgroundSession.Terminal] {
        guard reachable else { return [] }
        let list = try run("""
        tell application id "\(bundleID)"
            set out to {}
            repeat with term in every terminal
                set end of out to (tty of term) & tab & (name of term)
            end repeat
            return out
        end tell
        """, test: NSAppleEventDescriptor.list())
        guard list.numberOfItems > 0 else { return [] }
        return (1...list.numberOfItems).compactMap { index in
            let parts = (list.atIndex(index)?.stringValue ?? "").split(separator: "\t", maxSplits: 1).map(String.init)
            return parts.count == 2 ? BackgroundSession.Terminal(tty: parts[0], title: parts[1]) : nil
        }
    }

    /// The tty of the terminal focused in Ghostty's front window.
    nonisolated static func focusedTTY() throws(Failure) -> String? {
        guard reachable else { return nil }
        return try run("""
        tell application id "\(bundleID)" to get tty of focused terminal of selected tab of front window
        """, test: fake.withLock { $0.focused }.map { NSAppleEventDescriptor(string: $0) } ?? NSAppleEventDescriptor.null()).stringValue
    }

    /// The Automation prompt, from a harmless call (Setup › Allow, Settings › Ghostty › Test).
    static func requestAccess() async -> Access {
        await Task.detached { access(ask: true) }.value
    }

    // MARK: The one way in

    nonisolated private static let queue = DispatchQueue(label: "hq.ghostty", qos: .userInitiated)

    /// A script, on the serial queue, Ghostty given `timeout` seconds per Apple event. A test copy runs none: it records
    /// the script and answers `test`.
    @discardableResult
    nonisolated private static func run(_ body: String, timeout: Int = Ghostty.timeout,
                                        test: @autoclosure () -> NSAppleEventDescriptor = NSAppleEventDescriptor()) throws(Failure) -> NSAppleEventDescriptor {
        let source = "with timeout of \(timeout) seconds\n\(body)\nend timeout"
        if faked { return record(source, answer: test()) }
        let outcome = queue.sync { () -> (NSAppleEventDescriptor?, NSDictionary?) in
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            return (result, error)
        }
        if let error = outcome.1 {
            let code = error[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -1743 { throw .notPermitted }
            if code == Int(errAETimeout) { throw .timedOut }
            throw .script(error[NSAppleScript.errorMessage] as? String ?? "AppleScript error \(code)")
        }
        return outcome.0 ?? NSAppleEventDescriptor()
    }

    nonisolated private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    nonisolated private static var reachable: Bool { faked || isRunning }

    // MARK: The test copy's Ghostty

    /// A test copy (`APP_STORE`) never reaches Ghostty: its scripts go through the same queue and are recorded.
    nonisolated static let faked = !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty

    /// What the test copy's Ghostty says, and how its scripts ran.
    nonisolated struct Fake: Sendable {
        /// In front, and the tty it says is focused.
        var front = false
        var focused: String?
        /// How long each script takes.
        var delay: TimeInterval = 0
        var scripts: [String] = []
        var onMain = 0
        var running = 0
        var mostAtOnce = 0
    }

    nonisolated static let fake = Mutex(Fake())

    nonisolated private static func record(_ source: String, answer: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let main = Thread.isMainThread
        let delay = fake.withLock { fake in
            fake.scripts.append(source)
            if main { fake.onMain += 1 }
            return fake.delay
        }
        queue.sync {
            fake.withLock { fake in
                fake.running += 1
                fake.mostAtOnce = max(fake.mostAtOnce, fake.running)
            }
            Thread.sleep(forTimeInterval: delay)
            fake.withLock { $0.running -= 1 }
        }
        return answer
    }
}

extension AppModel {
    /// Runs a Ghostty call; a missing Automation grant or an unreachable Ghostty shows the banner.
    func ghostty(_ call: () throws -> Void) {
        do {
            try call()
            if problem == .ghosttyAccess || problem == .ghosttyUnreachable { problem = nil }
            setup.ghosttyAllowed = true
        } catch Ghostty.Failure.notPermitted {
            setup.ghosttyAllowed = false
            problem = .ghosttyAccess
        } catch {
            problem = .ghosttyUnreachable
            FileHandle.standardError.write(Data("HQ: Ghostty: \(error)\n".utf8))
        }
    }
}
