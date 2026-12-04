import AppKit
import HQKit
import SwiftUI
@testable import HQCore

/// Self-test: runs the app's real functions on sample data and a scratch vault, prints PASS or
/// FAIL per check, and quits with 0 or 1.
///   APP_STORE=/tmp/HQ-self.store HQ --selftest     (tools/selftest.sh)
///   HQ_OLD_STORE=<copy of a store>                  also checks that an older store opens
enum SelfTest {
    static var requested: Bool { TestRun.selfTest }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a file in /tmp")
            finish(code: 1)
            return
        }
        Task {
            // The window brings the Undo manager.
            for _ in 0..<100 where model.window == nil { try? await Task.sleep(for: .milliseconds(20)) }
            let missing = KitIcon.allCases.filter { $0.nsImage == nil }.map(\.rawValue)
            check("every KitIcon has its Phosphor SVG", missing.isEmpty, missing.joined(separator: ", "))
            menuBarChecks()
            oldStore()
            // A transcript read again a tenth of a second after Claude writes, not a second (T-1037).
            AppModel.transcriptReadGap = 0.1
            SeedData.fill(model, now: .now)
            let barMenu = NSHostingMenu(rootView: MenuBarMenu().environment(model))
            barMenu.update()
            let titles = barMenu.items.filter { !$0.isSeparatorItem }.map(\.title)
            let focus = barMenu.items.first { $0.title == "Focus" }?.submenu
            focus?.update()
            let first = focus?.items.first?.title ?? ""
            check("the menu bar icon's menu: Open HQ first, then Reminders, New Task…, New Reminder…, Focus ▸, Restart HQ, Quit HQ (T-325, T-336)",
                  titles.first == "Open HQ" && titles.contains { $0.hasPrefix("Reminders") } && titles.contains("New Task…")
                  && titles.contains("New Reminder…") && titles.last == "Quit HQ" && titles.dropLast().last == "Restart HQ", "\(titles)")
            let firstTeam = model.menuBarRows.first.map { model.sessionTree.root(of: $0.session.id) }
            check("its Focus lists the teams that wait on the user first, names cut at 30",
                  model.menuBarRows.first.map { first == MenuBarMenu.title($0.session) } ?? false
                  && firstTeam.map { root in model.blockedSessions.contains { model.sessionTree.root(of: $0.id) == root } } ?? false
                  && (focus?.items ?? []).allSatisfy { ($0.title.components(separatedBy: " · ").first ?? "").count <= MenuBarMenu.nameLimit }
                  && (focus?.items.count ?? 0) == model.menuBarRows.count, "\(first), \(focus?.items.count ?? 0) of \(model.menuBarRows.count)")
            let appMenu = (NSApp.mainMenu?.items.first?.submenu?.items ?? []).filter { !$0.isSeparatorItem }.map(\.title)
            let quit = appMenu.firstIndex { $0.hasPrefix("Quit") }
            check("the HQ menu has Restart HQ right above Quit HQ (T-336)", quit.map { $0 > 0 && appMenu[$0 - 1] == "Restart HQ" } ?? false, "\(appMenu)")
            let restarts = RecordedWorld.restarts
            model.restart()
            check("Restart HQ in a test run is only counted", RecordedWorld.restarts == restarts + 1)
            await noticeChecks(model)
            await faceChecks(model)
            projectChecks(model)
            quickOpenChecks(model)
            projectCostChecks(model)
            pagePerfChecks(model)
            resizePerfChecks(model)
            indexPerfChecks(model)
            await projectManageChecks(model)
            await sessionChecks(model)
            await sessionFixChecks(model)
            await vaultChecks(model)
            await archiveChecks(model)
            await artifactLinkChecks(model)
            await projectArchiveChecks(model)
            await cliChecks(model)
            await cliFixChecks(model)
            await doingSinceChecks(model)
            await roleChecks(model)
            await cliTeamChecks(model)
            await cliSessionLifeChecks(model)
            await lateStartChecks(model)
            await githubFixChecks(model)
            await editorChecks(model)
            await slackChecks(model)
            labelChecks(model)
            spoolChecks(model)
            menuChecks(model)
            await sessionMenuBarChecks(model)
            keysChecks()
            await pageFixChecks(model)
            await stabilityChecks(model)
            storageChecks()
            pluginVersionChecks()
            await modelChecks(model)
            await undoStepChecks(model)
            await answerChecks(model)
            await outlineModelChecks(model)
            await pageModelChecks(model)
            TestResults.end("selftest")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    // MARK: Sessions

    /// A command through the socket's router, as `hq` sends it.
    @discardableResult
    static func agent(_ command: String, _ args: [String: String]) -> JSONObject {
        let object = agentReply(command, args)
        return object["result"] as? JSONObject ?? object
    }

    /// The whole reply, warnings included, as the socket makes it: what the call reads from disk first, then the call (T-471).
    static func agentReply(_ command: String, _ args: [String: String]) -> JSONObject {
        let request = JSON.data(["command": command, "args": args])
        let done = AgentPrepare.run(request)
        defer { done?() }
        return (try? JSONSerialization.jsonObject(with: AgentRouter.handle(request))) as? JSONObject ?? [:]
    }

    /// A refused call's error: its code and message.
    static func failure(_ result: JSONObject) -> (code: String, message: String)? {
        (result["error"] as? JSONObject).map { ($0["code"] as? String ?? "", $0["message"] as? String ?? "") }
    }

    static func hook(_ name: String, _ id: String, _ extra: String = "", pid: Int32? = nil, ghostty: Bool? = nil) {
        var args = ["event": "{\"hook_event_name\":\"\(name)\",\"session_id\":\"\(id)\",\"cwd\":\"\(FileManager.default.currentDirectoryPath)\"\(extra)}"]
        if let pid { args["pid"] = "\(pid)" }
        if let ghostty { args["ghostty"] = ghostty ? "true" : "false" }
        agent("hook", args)
    }

    /// Ends Undo's group as the end of an event does: a test copy gets no events, so without it every change since the last
    /// Undo is one step (T-909). The next change is then an Undo step of its own; a group that stays open fails.
    static func undoStep(_ model: AppModel) async {
        guard let undo = model.undoManager else { return }
        await UITest.endUndoGroup(model)
        for _ in 0..<50 where undo.groupingLevel > 0 { try? await Task.sleep(for: .milliseconds(20)) }
        if undo.groupingLevel > 0 { check("Undo's group closes between two steps", false, "still open, level \(undo.groupingLevel)") }
    }

    /// Two changes with a step between: one Undo takes back the second alone (T-909).
    private static func undoStepChecks(_ model: AppModel) async {
        guard let task = model.addTask(status: .todo, title: "Two steps"), model.undoManager != nil else { return }
        await undoStep(model)
        model.setStatus(task.id, .doing)
        await undoStep(model)
        model.setStatus(task.id, .done)
        model.undoManager?.undo()
        check("with a step between two changes, Undo takes back the second alone", model.task(task.id)?.status == .doing,
              String(describing: model.task(task.id)?.status))
        model.deleteTasks([task.id])
    }

    /// A check of what happens a moment later: passes as soon as `ok` holds, at most `seconds`.
    static func expect(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "", within seconds: Double = 3) async {
        var passed = ok()
        let deadline = Date.now.addingTimeInterval(seconds)
        while !passed && Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
            passed = ok()
        }
        check(name, passed, passed ? "" : detail())
    }

    /// Waits until HQ's queued note writes have landed and it knows they have.
    static func notesWritten(_ model: AppModel) async {
        model.flushNoteWrites()
        for _ in 0..<200 where !model.pendingWrites.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        model.flushNoteWrites()
    }

    /// A read of the vault, once it has finished: after one already going on.
    static func vaultRead(_ model: AppModel) async {
        for _ in 0..<150 where model.vaultScanning { try? await Task.sleep(for: .milliseconds(20)) }
        model.rescanVault()
        for _ in 0..<150 where model.vaultScanning { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// Waits for the reads of sessions' files a hook started off the main thread (T-683).
    static func settleReads(_ model: AppModel) async {
        for _ in 0..<200 where model.sessionReads > 0 { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// What a check needs: a lookup that found nothing records one FAIL naming it.
    static func require<T>(_ what: String, _ value: T?) -> T? {
        if value == nil { check("the self-test finds \(what)", false, "not found") }
        return value
    }

    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        TestResults.check(name, ok, detail)
    }

    /// Quits through NSApp.terminate and closes sheets first: an open sheet refuses terminate.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
