import AppKit
import HQKit

/// Quitting, restarting and bringing HQ forward.
extension AppModel {
    /// Before HQ quits: the editors' text by their rule, the open sheet closed, every prompt HQ holds handed to the next HQ
    /// (its hook asks it again; the terminal's dialog stays up), and the notifications, seen marks and sessions changed in
    /// the last second.
    func saveForQuit() {
        window?.makeFirstResponder(nil)
        editingDescription = nil
        for prompt in prompts {
            AppLog.write("answers: HQ quits, \(prompt.kind.rawValue) \(prompt.id.uuidString.prefix(8)) handed to the next HQ", to: "sessions.log")
        }
        prompts.removeAll()
        PromptWaits.shared.handOver(within: 0.5)
        closeModal()
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        saveNoticesNow()
        saveAttentionNow()
        saveSessionsNow()
    }

    /// Restart HQ (T-336): it quits, and a small shell opens it again once this process is gone (giving up after a minute,
    /// should the quit be cancelled).
    func restart() {
        world.restart()
    }

    static func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "for i in $(seq 300); do kill -0 \"$1\" 2>/dev/null || break; sleep 0.2; done; kill -0 \"$1\" 2>/dev/null || open \"$0\"",
                             Bundle.main.bundlePath, "\(ProcessInfo.processInfo.processIdentifier)"]
        do { try process.run() } catch { return }
        NSApp.terminate(nil)
    }

    /// HQ's window in front from any app, even after ⌘W hid it (T-318) or on another Space (T-380): an activation the app
    /// in front can't refuse, which takes the user to the window's Space as macOS's own apps do. A test copy that stays
    /// behind only shows its window, behind the user's.
    func bringForward() {
        if TestRun.selfTest { Self.forwardCalls.append(world.staysBehind ? "stays behind" : "activate ignoring other apps") }
        guard !world.staysBehind else {
            window?.orderBack(nil)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        guard let window else { return }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak window] in
            guard let window else { return }
            AppLog.write("bring forward: active \(NSApp.isActive), key \(window.isKeyWindow), on this Space \(window.isOnActiveSpace)", to: "window.log")
        }
    }

    /// The activations bringForward asked for, recorded only for the self-test.
    static var forwardCalls: [String] = []
}
