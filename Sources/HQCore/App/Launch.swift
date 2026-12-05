import AppKit

/// Starts the CLI when there is a command after the app's name, else the app: the HQ and HQDev executables call it.
public enum HQLaunch {
    public static func run() {
        // A write to a socket or pipe whose reader left fails with EPIPE, never stops the app or the CLI (T-686).
        signal(SIGPIPE, SIG_IGN)
        if let code = AgentCLI.runIfRequested() { exit(code) }
        if refusesTestCopy() { exit(0) }
        LaunchLog.mark("main")
        // Tooltips come almost at once, everywhere (2026-11-10): set before AppKit reads it.
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": Motion.tooltipMilliseconds])
        // A test copy crashes at an exception AppKit would catch: caught after unwinding a Swift task, it crashes a later
        // main-actor check instead, whose report names the wrong place (T-1143).
        if isTestCopy { UserDefaults.standard.register(defaults: ["NSApplicationCrashOnExceptions": true]) }
        // Test and snapshot runs wait on what shows: nothing slides or fades.
        let env = ProcessInfo.processInfo.environment
        Motion.still = (TestRun.uiTest || TestRun.selfTest || env["APP_SNAPSHOT"] != nil) && env["HQ_MOTION"] != "1"
        HQApp.main()
    }

    /// A test copy: build.sh --dev's, with its own bundle id.
    static var isTestCopy: Bool { Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true }

    /// A test copy (build.sh --dev, its own bundle id) started as the app without APP_STORE would open the user's store
    /// and socket: it says so in launch.log and quits.
    static func refusesTestCopy() -> Bool {
        guard isTestCopy, !Store.isOverridden else { return false }
        let line = "refused: the test copy \(Bundle.main.bundlePath) started without APP_STORE, from \(process(getppid()))"
        print("HQ \(line)")
        AppLog.write(line, to: "launch.log")
        AppLog.flush()
        return true
    }

    /// A process's pid and name, for the launch log.
    static func process(_ pid: pid_t) -> String {
        var path = [UInt8](repeating: 0, count: Int(MAXPATHLEN))
        let length = Int(proc_pidpath(pid, &path, UInt32(path.count)))
        let name = length > 0 ? (String(decoding: path.prefix(length), as: UTF8.self) as NSString).lastPathComponent : "?"
        return "\(name) (\(pid))"
    }
}
