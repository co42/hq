import Foundation
import HQKit
@testable import HQCore

/// Shell, the one process runner, on real tools: status, output and errors, the environment it adds, a tool that
/// isn't there, and both pipes full at once. A test copy's World runs no process: Setup › Install is recorded.
extension SelfTest {
    static func shellChecks(_ model: AppModel) async {
        let echo = await run("/bin/echo", ["one", "two"])
        check("Shell: a tool's status and output", echo.status == 0 && echo.out == "one two\n" && echo.err.isEmpty, "\(echo)")
        let failed = await run("/bin/sh", ["-c", "echo out; echo err >&2; exit 3"])
        check("Shell: a failing tool's status, output and errors apart", failed.status == 3 && failed.out == "out\n" && failed.err == "err\n",
              "\(failed)")
        let added = await run("/bin/sh", ["-c", "echo $HQ_SHELL_CHECK"], environment: ["HQ_SHELL_CHECK": "added"])
        check("Shell: the environment it's given adds to HQ's", added.out == "added\n", added.out)
        let missing = await run("/nonexistent/tool", [])
        check("Shell: a tool that isn't there fails, saying why", missing.status == -1 && !missing.err.isEmpty, "\(missing)")
        // 200 KB on each pipe, stderr first: read one after the other, the tool would block on a full stderr forever.
        let full = await run("/bin/sh", ["-c", "head -c 200000 /dev/zero | tr '\\0' e >&2; head -c 200000 /dev/zero | tr '\\0' o"])
        check("Shell: both pipes full at once", full.ok && full.output.count == 200_000 && full.errors.count == 200_000,
              "status \(full.status), \(full.output.count) out, \(full.errors.count) err")

        let logged = RecordedWorld.log.count
        model.installPlugin()
        let deadline = Date.now.addingTimeInterval(3)
        while model.pluginInstalling && Date.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        check("Setup › Install in a test copy runs no installer: the World records it", !model.pluginInstalling && model.pluginError == nil
              && Array(RecordedWorld.log.dropFirst(logged)) == ["install plugin install.sh"], "\(RecordedWorld.log.dropFirst(logged))")
    }

    /// Off the main thread, as the World runs them.
    private static func run(_ tool: String, _ arguments: [String], environment: [String: String] = [:]) async -> Shell.Result {
        await Task.detached { Shell.run(tool, arguments, environment: environment) }.value
    }
}
