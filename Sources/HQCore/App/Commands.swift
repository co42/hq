import HQKit
import SwiftUI

/// The menu bar (DESIGN.md §13). Task items whose keys are also text keys carry their shortcut
/// only while the outline has the keyboard, so editors keep ⌘Return, ⇧Return, ⌘⌫ and ⇧ with arrows.
struct HQCommands: Commands {
    let model: AppModel
    @ObservedObject var menu: MenuState
    let quickOpen: () -> Void
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some Commands {

        // Right above Quit HQ (T-336).
        CommandGroup(before: .appTermination) {
            Button("Restart HQ") { model.restart() }
        }

        // Closing the window hides it; Window › HQ brings it back.
        CommandGroup(before: .windowList) {
            Button("HQ") {
                if let window = model.window { window.makeKeyAndOrderFront(nil) } else { openWindow(id: "main") }
            }
            .keyboardShortcut("0")
            Divider()
        }

        CommandGroup(replacing: .saveItem) {
            Button("Close") {
                // The modal's sheet, or the window under it, has the keyboard: the modal closes first.
                let key = NSApp.keyWindow
                if model.modal != nil, key == nil || key === model.window || key?.sheetParent === model.window {
                    model.closeModal()
                } else {
                    key?.performClose(nil)
                }
            }
                .keyboardShortcut("w")
        }

        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") {
                model.settingsTab = .keys
                openSettings()
            }
        }

        CommandGroup(replacing: .newItem) {
            Button("New Task…") { model.beginTask(.todo) }
                .keyboardShortcut("n")
            Button("New Backlog Task…") { model.beginTask(.backlog) }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Button("New File…") { model.beginNewFile() }
                .keyboardShortcut("n", modifiers: [.command, .control])
            Button("New Session…") { model.beginStart() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("New Reminder…") { model.beginReminder() }
                .keyboardShortcut("r", modifiers: [.command, .control])
            Button("Remind Me…") { if let route = menu.remindable { model.beginReminder(about: route) } }
                .disabled(menu.remindable == nil)
            Divider()
            // ⌘P opens it too (AppDelegate), as in Zed: HQ prints nothing.
            Button("Quick Open…", action: quickOpen)
                .keyboardShortcut(menu.editorFormat ? nil : KeyboardShortcut("k"))
            Divider()
            Button(menu.outside ?? "Open Outside HQ") { model.openOutside(model.menuRoute) }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(menu.outside == nil)
            Button("Copy Link") { if let link = menu.link { Pasteboard.copy(link) } }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(menu.link == nil)
            Divider()
            Button("Import Artifact…") { model.beginImport() }
        }

        // On, with their keys, only while a markdown editor has the keyboard: Quick Open and Task › Open keep ⌘K and ⌘I elsewhere.
        CommandGroup(replacing: .textFormatting) {
            let editor = menu.editorFormat
            Button("Bold") { model.keyboardEditor()?.wrap("**") }
                .keyboardShortcut(editor ? KeyboardShortcut("b") : nil)
                .disabled(!editor)
            Button("Italic") { model.keyboardEditor()?.wrap("_") }
                .keyboardShortcut(editor ? KeyboardShortcut("i") : nil)
                .disabled(!editor)
            Button("Add Link") { model.keyboardEditor()?.link() }
                .keyboardShortcut(editor ? KeyboardShortcut("k") : nil)
                .disabled(!editor)
        }

        CommandGroup(after: .textEditing) {
            Button("Find…") { model.focusSearch() }
                .keyboardShortcut("f")
            Button("Find Next") { model.findInEditor(.nextMatch) }
                .keyboardShortcut("g")
                .disabled(!menu.editorFind && !menu.pageFind)
            Button("Find Previous") { model.findInEditor(.previousMatch) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(!menu.editorFind && !menu.pageFind)
            Button("Jump to Search Field") { model.focusToolbarSearch() }
                .keyboardShortcut("f", modifiers: [.command, .option])
        }

        CommandGroup(before: .toolbar) {
            Button(menu.showBacklog ? "Hide Backlog" : "Show Backlog") { model.showBacklog.toggle() }
                .keyboardShortcut("b", modifiers: [.command, .control])
            Button(menu.showDone ? "Hide Done" : "Show Done") { model.showDone.toggle() }
            Divider()
            ForEach(menu.sectionOrder, id: \.self) { section in
                Button(menu.folded.contains(section) ? "Show \(section.title)" : "Hide \(section.title)") {
                    model.folded.formSymmetricDifference([section])
                }
            }
            Divider()
            Button("Refresh Pull Requests") { model.refreshGitHub() }
                .disabled(!menu.github)
            Picker("Pull Requests", selection: Binding(get: { menu.prFilter }, set: { model.prFilter = $0 })) {
                ForEach(PRFilter.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Show Drafts", isOn: Binding(get: { menu.reviewDrafts }, set: { model.reviewDrafts = $0 }))
            Toggle("Pinned Files and Artifacts Only", isOn: Binding(get: { menu.pinnedOnly }, set: { model.pinnedOnly = $0 }))
            Menu("Projects") {
                ProjectsMenuItems(model: model, rows: menu.projectRows, filtering: menu.projectsFiltered)
            }
            Divider()
            // An expanded diagram takes them while it shows (T-490).
            Button("Zoom In") { model.zoom(by: 1) }
                .keyboardShortcut("+")
                .disabled(!menu.diagram && menu.zoom >= (Zoom.steps.last ?? 1))
            Button("Zoom Out") { model.zoom(by: -1) }
                .keyboardShortcut("-")
                .disabled(!menu.diagram && menu.zoom <= (Zoom.steps.first ?? 1))
            Button("Zoom to Fit") { model.diagramZoom.fit() }
                .keyboardShortcut("9")
                .disabled(!menu.diagram)
            Button("Actual Size") { if menu.diagram { model.diagramZoom.set(1) } else { model.zoom = 1 } }
                .disabled(!menu.diagram && menu.zoom == 1)
            Divider()
            Button("Reload Page") { model.artifactReloads += 1 }
                .keyboardShortcut("r")
                .disabled(!menu.artifact)
            Divider()
        }

        CommandMenu("Go") {
            Button("Reminders") { model.remindersShown ? (model.remindersShown = false) : model.showReminders() }
                .keyboardShortcut("j")
            Button("Back") { model.back() }
                .keyboardShortcut("[")
                .disabled(!menu.canGoBack)
            Button("Archive") { model.openArchive() }
                .keyboardShortcut("a", modifiers: [.command, .shift])
            Divider()
            Button("Next Review") { if case .github(let url) = model.modal { model.goToNextReview(from: url) } }
                .disabled(!menu.nextReview)
        }

        CommandMenu("Task") {
            let task = menu.task
            // Keys that are also text keys bind only while the outline has the keyboard: ⌘Return and ⌘⌫ on
            // rows and titles, the others on rows. The outline takes the same keys itself first.
            let keys = menu.outlineKeyboard != .none
            let rows = menu.outlineKeyboard == .rows
            Button("Open") { if let task { model.open(.task(task)) } }
                .keyboardShortcut(menu.editorFormat ? nil : KeyboardShortcut("i"))
                .disabled(task == nil || menu.inModal)
            let several = menu.tasks.count > 1
            Button("Next Status") { model.nextStatus(menu.tasks) }
                .keyboardShortcut(keys ? KeyboardShortcut(.return, modifiers: .command) : nil)
                .disabled(task == nil)
            Button(several ? (menu.allDone ? "Mark \(menu.tasks.count) Not Done" : "Mark \(menu.tasks.count) Done")
                   : menu.taskIsDone ? "Mark Not Done" : "Mark Done") { model.markDone(menu.tasks) }
                .disabled(task == nil)
            Menu("Status") {
                ForEach(TaskStatus.allCases) { status in
                    Toggle(status.title, isOn: Binding(get: { menu.taskStatus == status },
                                                       set: { _ in for id in menu.tasks { model.setStatus(id, status) } }))
                }
            }
            .disabled(menu.tasks.isEmpty)
            Divider()
            Button(menu.taskDescriptionShown ? "Hide Description" : "Show Description") { model.toggleDescriptions(menu.tasks) }
                .keyboardShortcut(rows ? KeyboardShortcut(.return, modifiers: .shift) : nil)
                .disabled(task == nil || menu.inModal)
            Button("Edit Description") { if let task { model.editDescription(task) } }
                .keyboardShortcut(menu.outlineKeyboard == .title ? KeyboardShortcut(.return, modifiers: .shift) : nil)
                .disabled(task == nil)
            Button("Add Subtask") {
                guard let task, let added = model.addSubtask(to: task) else { return }
                // In the task's modal, its list shows the new subtask; on the page, its title edits.
                if !menu.inModal { model.outlineFocus = .title(added.id, by: 0) }
            }
                .disabled(task == nil)
            Button("Start Session…") { if let task { model.beginStart(task: task) } }
                .keyboardShortcut(.return, modifiers: [.command, .option])
                .disabled(task == nil)
            Button("Link…") { if let task { model.showLinkPicker(task) } }
                .disabled(task == nil || menu.inModal || several)
            Button(menu.taskBlocked ? "Unblock" : "Block…") {
                guard let task else { return }
                if menu.taskBlocked { model.unblock(task) } else { model.showHoldPicker(task, .block) }
            }
                .keyboardShortcut(rows ? KeyboardShortcut("b", modifiers: []) : nil)
                .disabled(task == nil || menu.inModal || several)
            // In the task's window, its Blocked row's reason takes the keyboard.
            Button("Edit Reason…") {
                guard let task else { return }
                if menu.inModal { model.reasonFocus = task } else { model.showHoldPicker(task, .block) }
            }
                .disabled(task == nil || !menu.taskBlocked || several)
            Button("Blocked By…") { if let task { model.showHoldPicker(task, .blockedBy) } }
                .keyboardShortcut(rows ? KeyboardShortcut("b", modifiers: .shift) : nil)
                .disabled(task == nil || menu.inModal || several)
            Button("After…") { if let task { model.showHoldPicker(task, .after) } }
                .keyboardShortcut(rows ? KeyboardShortcut("a", modifiers: []) : nil)
                .disabled(task == nil || menu.inModal || several)
            Divider()
            Button(menu.tasksToBacklog ? (several ? "Move \(menu.tasks.count) to Backlog" : "Move to Backlog")
                   : (several ? "Move \(menu.tasks.count) Out of the Backlog" : "Move Out of the Backlog")) {
                model.toggleBacklog(menu.tasks)
            }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(task == nil)
            // A top-level task with everything under it (T-471); Mail's key. In the Archive, Unarchive.
            Button(menu.archivedStory != nil ? "Unarchive" : several ? "Archive \(menu.tasks.count)" : "Archive") {
                if let story = menu.archivedStory { model.unarchiveFromWindow(story) } else { model.archive(menu.tasks) }
            }
                .keyboardShortcut("a", modifiers: [.command, .control])
                .disabled(menu.archivedStory == nil && !menu.taskIsTop)
            // Every story done throughout, asked first (T-537).
            Button("Archive All Done…") { model.archiveAllDone() }
            Button("Move Up") { model.shiftTasks(menu.tasks, by: -1) }
                .keyboardShortcut(rows ? KeyboardShortcut(.upArrow, modifiers: .shift) : nil)
                .disabled(task == nil)
            Button("Move Down") { model.shiftTasks(menu.tasks, by: 1) }
                .keyboardShortcut(rows ? KeyboardShortcut(.downArrow, modifiers: .shift) : nil)
                .disabled(task == nil)
            Button("Indent") { model.indentTasks(menu.tasks) }
                .keyboardShortcut(rows ? KeyboardShortcut(.rightArrow, modifiers: .shift) : nil)
                .disabled(task == nil)
            Button("Outdent") { model.outdentTasks(menu.tasks) }
                .keyboardShortcut(rows ? KeyboardShortcut(.leftArrow, modifiers: .shift) : nil)
                .disabled(task == nil)
            Divider()
            Button(several ? "Copy \(menu.tasks.count) Tasks" : "Copy Task") { model.copy(menu.tasks.map { .task($0) }) }
            .disabled(task == nil)
            Button(several ? "Delete \(menu.tasks.count) Tasks" : "Delete") { model.deleteTasks(menu.tasks) }
                .keyboardShortcut(keys ? KeyboardShortcut(.delete, modifiers: .command) : nil)
                .disabled(task == nil)
        }

        CommandMenu("Session") {
            let session = menu.session
            Button(menu.sessionRunning || session == nil ? "Focus" : "Resume") { if let session { model.open(session) } }
                .keyboardShortcut("o")
                .disabled(session == nil || !menu.sessionCanFocus)
            Button("Open") { if let session { model.open(.session(session)) } }
                .disabled(session == nil)
            // ⌘↓ shows and ⌘↑ hides, as Finder's open and enclosing keys, only while the cards have the keyboard.
            Button(menu.teamShown ? "Hide Its Sessions" : "Show Its Sessions") {
                guard let session else { return }
                if menu.teamShown { model.foldTeam() } else { model.toggleTeam(model.sessionTree.root(of: session)) }
            }
                .keyboardShortcut(menu.cardsKeyboard ? KeyboardShortcut(menu.teamShown ? .upArrow : .downArrow, modifiers: .command) : nil)
                .disabled(!menu.sessionHasTeam)
            Divider()
            Button("Start Child Session…") { if let session { model.beginStart(parent: session, push: model.modal != nil) } }
                .disabled(session == nil || !menu.sessionRunning)
            Button("Start Session from Its History…") { if let session { model.beginStart(history: session, push: model.modal != nil) } }
                .disabled(session == nil)
            Divider()
            // As its context menu's (T-694): typed in its terminal while it waits.
            Picker("Model", selection: Binding(get: { menu.sessionModel }, set: { if let session { model.changeRun(session, model: $0) } })) {
                ForEach(ClaudeModel.aliases, id: \.self) { Text(ClaudeModel.family($0)).tag($0) }
            }
                .disabled(!menu.sessionCanChangeRun)
            Picker("Effort", selection: Binding(get: { menu.sessionEffort }, set: { if let session { model.changeRun(session, effort: $0) } })) {
                ForEach(ClaudeModel.efforts, id: \.self) { Text(ClaudeModel.effortTitle($0)).tag($0) }
            }
                .disabled(!menu.sessionCanChangeRun)
            Picker("Role", selection: Binding(get: { menu.sessionRole }, set: { if let session { model.changeRole(session, to: $0.isEmpty ? nil : $0) } })) {
                Text("None").tag("")
                Divider()
                ForEach(menu.roleNames, id: \.self) { Text($0).tag($0) }
            }
                .disabled(!menu.sessionCanChangeRun)
            // Its own project, else its team's tasks and folder say (T-863).
            Picker("Project", selection: Binding(get: { menu.sessionProject }, set: { if let session { model.setSessionProject(session, $0.isEmpty ? nil : $0) } })) {
                Text("From Its Tasks and Folder").tag("")
                Divider()
                ForEach(menu.projectNames, id: \.self) { Text($0).tag($0) }
            }
                .disabled(session == nil)
            Divider()
            Menu("Move Under") {
                if let session {
                    ForEach(menu.moveUnder, id: \.self) { id in
                        if let row = model.sessionRows.first(where: { $0.session.id == id }) {
                            Button { model.setParent(session, to: id) } label: {
                                Label { Text(MenuAction.short(row.session.name)) } icon: { Image(nsImage: MenuBarMenu.face(row.session, depth: row.depth)) }
                            }
                        }
                    }
                }
            }
                .disabled(menu.moveUnder.isEmpty)
            Button("Make Root") { if let session { model.setParent(session, to: nil) } }
                .disabled(!menu.sessionHasParent)
            // As the Task menu's moves; their keys only while the cards have the keyboard. A card on two columns moves on
            // screen: its ⇧→ and ⇧← say Move Right and Move Left.
            Button("Move Up") { if let session { model.move(session: session, .up) } }
                .keyboardShortcut(menu.cardsKeyboard ? KeyboardShortcut(.upArrow, modifiers: .shift) : nil)
                .disabled(!menu.sessionUp)
            Button("Move Down") { if let session { model.move(session: session, .down) } }
                .keyboardShortcut(menu.cardsKeyboard ? KeyboardShortcut(.downArrow, modifiers: .shift) : nil)
                .disabled(!menu.sessionDown)
            Button(menu.sessionMovesOnScreen ? "Move Right" : "Indent") { if let session { model.move(session: session, .right) } }
                .keyboardShortcut(menu.cardsKeyboard ? KeyboardShortcut(.rightArrow, modifiers: .shift) : nil)
                .disabled(!menu.sessionRight)
            Button(menu.sessionMovesOnScreen ? "Move Left" : "Outdent") { if let session { model.move(session: session, .left) } }
                .keyboardShortcut(menu.cardsKeyboard ? KeyboardShortcut(.leftArrow, modifiers: .shift) : nil)
                .disabled(!menu.sessionLeft)
            Divider()
            Button("Restart Session") { if let session { model.restartSession(session) } }
                .disabled(!menu.sessionRestartable)
            Button("Clear Conversation") { if let session { model.clearConversation(session) } }
                .disabled(!menu.sessionRestartable)
            Button("Start Again") { if let session { model.startAgain(session) } }
                .disabled(!menu.sessionCanStartAgain)
            Button("Close Session") { if let session { model.closeSession(session) } }
                .disabled(session == nil || !menu.sessionClosable)
                .help(menu.sessionNotReporting ? "Removes the card; its Claude keeps running in its tab, where /exit quits it" : "")
            Button(menu.teamOpenCount > 0 ? "Close Team (\(menu.teamOpenCount) session\(menu.teamOpenCount == 1 ? "" : "s"))…" : "Close Team…") {
                if let session { model.closeTeam(session) }
            }
                .disabled(menu.teamOpenCount == 0)
            Button(menu.restartIdleCount > 0 ? "Restart Idle Sessions (\(menu.restartIdleCount))…" : "Restart Idle Sessions…") { model.restartIdleSessions() }
                .disabled(menu.restartIdleCount == 0)
            Divider()
            Button("Rename…") { if let session { model.beginRename(session) } }
                .disabled(!menu.sessionRenamable)
            Button("Randomize Face") { if let session { model.randomizeFace(session) } }
                .disabled(session == nil)
            Divider()
            Button("Copy Session") { if let session { model.copy([.session(session)]) } }
                .disabled(session == nil)
            Button("Copy Resume Command") { if let item = model.session(session) { Pasteboard.copy(item.resumeCommand) } }
                .disabled(session == nil)
            Button("Copy Session ID") { if let session { Pasteboard.copy(session) } }
                .disabled(session == nil)
            Divider()
            Button("Start Review Session…") {
                if case .github(let url) = model.menuRoute, let item = model.githubItem(url) { model.beginStart(pullRequest: item, push: model.modal != nil) }
            }
            .disabled(!menu.pullRequest)
            Divider()
            Button("Closed Sessions") { model.open(.closedSessions) }
                .disabled(!menu.hasClosed)
            Button("Roles") { model.openRoles() }
        }

        CommandGroup(after: .pasteboard) {
            // The open note or role: its text in the editor.
            Button(menu.canEditRole ? "Edit Role" : "Edit File") {
                if case .file(let id) = model.modal { model.beginFileEdit(id) } else if model.modal == .roles { model.beginRoleEdit(.text) }
            }
                .keyboardShortcut("e")
                .disabled(!menu.canEditFile && !menu.canEditRole)
        }
    }
}
