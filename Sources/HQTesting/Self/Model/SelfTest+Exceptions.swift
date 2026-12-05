import AppKit
@testable import HQCore

/// An exception AppKit catches: its name, reason and stack go to exceptions.log, and HQ goes on (T-1168).
extension SelfTest {
    static func exceptionChecks() async {
        // Not installed, the throw below would crash the copy: this fails by name instead.
        check("the app reports what AppKit catches through CaughtExceptions", CaughtExceptions.installed)
        guard CaughtExceptions.installed else { return }
        let made = NSException(name: CaughtExceptions.probe, reason: "never thrown", userInfo: nil)
        check("the line has its name and reason, and says when it has no stack",
              CaughtExceptions.line(made) == "HQSelfTestProbe: never thrown\n  (no stack)", CaughtExceptions.line(made))
        // Thrown from a timer, no Swift frame between: AppKit's run loop catches it and reports it.
        let thrown = "HQSelfTestProbe: thrown by the self-test\n  0 "
        AppLog.expected.append(thrown)
        NSException(name: CaughtExceptions.probe, reason: "thrown by the self-test", userInfo: nil)
            .perform(NSSelectorFromString("raise"), with: nil, afterDelay: 0)
        let deadline = Date.now.addingTimeInterval(3)
        while AppLog.expected.contains(thrown), Date.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        check("a thrown exception AppKit catches writes its line with its stack to exceptions.log, and the copy goes on",
              !AppLog.expected.contains(thrown), "no line")
        AppLog.expected.removeAll { $0 == thrown }
    }
}
