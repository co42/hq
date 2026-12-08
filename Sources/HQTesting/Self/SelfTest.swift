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
    /// The keys each command returned in this section, held to the shape `hq help` gives it after the section.
    private static var returned: [String: Set<String>] = [:]

    /// A section of checks: its name for SELFTEST_ONLY and the results, and its run.
    struct Section {
        /// What a section reads that an earlier one makes in a full run: run alone, the runner makes it first.
        enum Need { case vault }

        let name: String
        var needs: Set<Need> = []
        let run: @MainActor (AppModel) async -> Void

        init(_ name: String, needs: Set<Need> = [], _ run: @escaping @MainActor (AppModel) async -> Void) {
            (self.name, self.needs, self.run) = (name, needs, run)
        }
    }

    /// Before the seed: what needs no data, and an older store opened.
    @MainActor static let early: [Section] = [
        Section("icons") { _ in iconChecks() },
        Section("menuBar") { _ in menuBarChecks() },
        Section("oldStore") { _ in oldStore() },
    ]

    /// On the seed, in this order; each leaves the page as TestReset sets it. tools/selftest.sh passes SELFTEST_ONLY=a,b.
    @MainActor static let sections: [Section] = [
        Section("menuBarIcon") { await menuBarIconChecks($0) },
        Section("notices") { await noticeChecks($0) },
        Section("faces") { await faceChecks($0) },
        Section("projects") { projectChecks($0) },
        Section("quickOpen") { quickOpenChecks($0) },
        Section("projectCost") { projectCostChecks($0) },
        Section("pagePerf") { pagePerfChecks($0) },
        Section("resizePerf") { resizePerfChecks($0) },
        Section("indexPerf") { indexPerfChecks($0) },
        Section("hookCost") { hookCostChecks($0) },
        Section("projectManage") { await projectManageChecks($0) },
        Section("sessions") { await sessionChecks($0) },
        Section("sessionFixes") { await sessionFixChecks($0) },
        Section("vault") { await vaultChecks($0) },
        Section("vaultSwitch") { await vaultSwitchChecks($0) },
        Section("archive", needs: [.vault]) { await archiveChecks($0) },
        Section("artifactLinks", needs: [.vault]) { await artifactLinkChecks($0) },
        Section("projectArchive", needs: [.vault]) { await projectArchiveChecks($0) },
        Section("cli", needs: [.vault]) { await cliChecks($0) },
        Section("cliFixes") { await cliFixChecks($0) },
        Section("statusSince", needs: [.vault]) { await statusSinceChecks($0) },
        Section("roles", needs: [.vault]) { await roleChecks($0) },
        Section("cliTeams", needs: [.vault]) { await cliTeamChecks($0) },
        Section("cliSessionLife") { await cliSessionLifeChecks($0) },
        Section("lateStart") { await lateStartChecks($0) },
        Section("githubFixes") { await githubFixChecks($0) },
        Section("editors") { await editorChecks($0) },
        Section("slack") { await slackChecks($0) },
        Section("labels", needs: [.vault]) { labelChecks($0) },
        Section("markdownStyle") { markdownStyleChecks($0); await missingImageChecks() },
        Section("cliRows", needs: [.vault]) { cliRowChecks($0) },
        Section("vaultReads") { vaultReadChecks($0) },
        Section("links") { linkChecks($0) },
        Section("prInbox", needs: [.vault]) { prInboxChecks($0) },
        Section("terminalLook") { terminalLookChecks($0) },
        Section("outlineLabels") { outlineLabelChecks($0) },
        Section("zoom") { zoomChecks($0) },
        Section("type faces") { typeFaceChecks($0) },
        Section("theme contrast") { _ in themeContrastChecks() },
        Section("numbers") { numberChecks($0) },
        Section("spool") { spoolChecks($0) },
        Section("menus", needs: [.vault]) { menuChecks($0) },
        Section("sessionMenuBar") { await sessionMenuBarChecks($0) },
        Section("keys") { _ in keysChecks() },
        Section("pageFixes", needs: [.vault]) { await pageFixChecks($0) },
        Section("stability") { await stabilityChecks($0) },
        Section("storage") { _ in storageChecks() },
        Section("pluginVersion") { _ in pluginVersionChecks() },
        Section("shell") { await shellChecks($0) },
        Section("exceptions") { _ in await exceptionChecks() },
        Section("prefs") { _ in prefsChecks() },
        Section("settings") { settingsChecks($0) },
        Section("model") { await modelChecks($0) },
        Section("undoSteps") { await undoStepChecks($0) },
        Section("answers") { await answerChecks($0) },
        Section("outlineModel") { await outlineModelChecks($0) },
        Section("pageModel", needs: [.vault]) { await pageModelChecks($0) },
    ]

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a file in /tmp")
            finish(code: 1)
            return
        }
        let only = ProcessInfo.processInfo.environment["SELFTEST_ONLY"].flatMap { $0.isEmpty ? nil : Set($0.split(separator: ",").map(String.init)) }
        let names = Set((early + sections).map(\.name))
        Task {
            // The window brings the Undo manager.
            for _ in 0..<100 where model.window == nil { try? await Task.sleep(for: .milliseconds(20)) }
            if let unknown = only?.subtracting(names), !unknown.isEmpty {
                check("SELFTEST_ONLY names sections the self-test has", false, unknown.sorted().joined(separator: ", "))
            }
            for section in early where only?.contains(section.name) ?? true { await run(section, model, reset: false) }
            // A transcript read again a tenth of a second after Claude writes, not a second (T-1037).
            AppModel.transcriptReadGap = 0.1
            SeedData.fill(model, now: .now)
            seedFiles = model.files
            for section in sections where only?.contains(section.name) ?? true { await run(section, model, reset: true) }
            TestResults.end("selftest")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    /// One section, timed; after it, what it left on the page is printed and reset.
    private static func run(_ section: Section, _ model: AppModel, reset: Bool) async {
        let start = Date.now
        if section.needs.contains(.vault), model.vault == nil {
            scratchVault(model)
            for _ in 0..<150 where model.vaultLoading { try? await Task.sleep(for: .milliseconds(20)) }
        }
        await section.run(model)
        shapeChecks(section.name)
        if reset { await seedFilesKept(section.name, model) }
        if reset {
            let left = TestReset.leaks(model, model.window)
            if !left.isEmpty { print("LEFT \(section.name): \(left.joined(separator: ", "))") }
            TestReset.page(model, model.window)
        }
        print(String(format: "SECTION %@ %.2fs", section.name, Date.now.timeIntervalSince(start)))
    }

    /// The seed's files, as the seed made them: every section leaves them, on the seed or in the scratch vault (T-1166).
    static var seedFiles: [FileItem] = []

    /// The seed's files already gone, named once by the section that lost them.
    private static var seedFilesGone: Set<String> = []

    /// A section that leaves one of the seed's files gone fails by name: the sections after it read them.
    private static func seedFilesKept(_ section: String, _ model: AppModel) async {
        for _ in 0..<150 where model.vaultLoading || model.vaultSync.scanning { try? await Task.sleep(for: .milliseconds(20)) }
        let gone = Set(seedFiles.map(\.title)).subtracting(model.files.map(\.title))
        let lost = gone.subtracting(seedFilesGone).sorted()
        seedFilesGone = gone
        if !lost.isEmpty { check("\(section) leaves the seed's files", false, "gone: \(lost.joined(separator: ", "))") }
    }

    private static func iconChecks() {
        let missing = KitIcon.allCases.filter { $0.nsImage == nil }.map(\.rawValue)
        check("every KitIcon has its Phosphor SVG", missing.isEmpty, missing.joined(separator: ", "))
    }

    /// The menu bar icon's menu, the HQ menu's Restart HQ, and Restart HQ in a test run.
    private static func menuBarIconChecks(_ model: AppModel) async {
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
    }

    // MARK: Sessions

    /// A command through the socket's router, as `hq` sends it.
    @discardableResult
    static func agent(_ command: String, _ args: [String: String]) -> JSONObject {
        let object = agentReply(command, args)
        return object["result"] as? JSONObject ?? object
    }

    /// What hq prints for a command, and what -q prints (nil: the same lines).
    static func agentText(_ command: String, _ args: [String: String]) -> (text: String, keys: [String]?) {
        let reply = agentReply(command, args)
        return (reply["text"] as? String ?? "", reply["keys"] as? [String])
    }

    /// The whole reply, warnings included, as the socket makes it: what the call reads from disk first, then the call (T-471).
    static func agentReply(_ command: String, _ args: [String: String]) -> JSONObject {
        let request = AgentRequest(command: command, args: args)
        let done = AgentPrepare.run(request)
        defer { done?() }
        let reply = (try? JSONSerialization.jsonObject(with: AgentRouter.handle(request))) as? JSONObject ?? [:]
        if reply["ok"] as? Bool == true, let result = reply["result"] as? JSONObject {
            let nested = result.values.flatMap { ($0 as? [JSONObject] ?? []).flatMap(\.keys) }
            returned[command, default: []].formUnion(Array(result.keys) + nested)
        }
        return reply
    }

    /// Every key a command returned, and every key of the items in its lists, is named in its `hq help` shape.
    private static func shapeChecks(_ section: String) {
        defer { returned = [:] }
        let drift = returned.keys.sorted().compactMap { name -> String? in
            guard let command = AgentCommands.all.first(where: { $0.name == name }), name != "hook" else { return nil }
            let words = command.output.matches(of: /[A-Za-z]+/).map { String($0.output) }
            let items = words.compactMap { AgentCommands.itemOutputs[$0] }.flatMap { $0.matches(of: /[A-Za-z]+/).map { String($0.output) } }
            let named = Set(words + items + (name == "ls" ? AgentCommands.listKinds : []))
            let missing = returned[name, default: []].subtracting(named)
            return missing.isEmpty ? nil : "\(name): \(missing.sorted().joined(separator: ", "))"
        }
        if !returned.isEmpty { check("every key a command returns in \(section) is in the shape hq help gives it", drift.isEmpty, drift.joined(separator: "; ")) }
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
        guard let undo = require("the window's Undo manager", model.undoManager) else { return }
        await UITest.endUndoGroup(model)
        for _ in 0..<50 where undo.groupingLevel > 0 { try? await Task.sleep(for: .milliseconds(20)) }
        if undo.groupingLevel > 0 { check("Undo's group closes between two steps", false, "still open, level \(undo.groupingLevel)") }
    }

    /// Two changes with a step between: one Undo takes back the second alone (T-909).
    private static func undoStepChecks(_ model: AppModel) async {
        guard let task = require("a task for two steps", model.addTask(status: .todo, title: "Two steps")),
              require("the window's Undo manager", model.undoManager) != nil else { return }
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
        for _ in 0..<200 where !model.vaultSync.pendingWrites.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        model.flushNoteWrites()
    }

    /// A read of the vault, once it has finished: after one already going on.
    static func vaultRead(_ model: AppModel) async {
        for _ in 0..<150 where model.vaultSync.scanning { try? await Task.sleep(for: .milliseconds(20)) }
        model.rescanVault()
        for _ in 0..<150 where model.vaultSync.scanning { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// Waits for the reads of sessions' files a hook started off the main thread (T-683).
    static func settleReads(_ model: AppModel) async {
        for _ in 0..<200 where model.runtime.sessionReads > 0 { try? await Task.sleep(for: .milliseconds(10)) }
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
