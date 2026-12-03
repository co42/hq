import AppKit
import HQKit

/// Sessions (PLAN.md §6): hook events move them, the store keeps them, Ghostty shows them.
extension AppModel {
    // MARK: Hook events

    /// One hook event from `hq hook`. Every event of every session lands here: keep it quick.
    /// What sessions did while HQ was off: the events `hq hook` kept (`HookSpool`), replayed in order with their times.
    func replayPendingHooks() {
        let url = Store.directory.appending(path: HookSpool.fileName)
        let taken = url.appendingPathExtension("replaying")
        try? FileManager.default.removeItem(at: taken)
        guard (try? FileManager.default.moveItem(at: url, to: taken)) != nil else { return }
        defer { try? FileManager.default.removeItem(at: taken) }
        guard let data = try? Data(contentsOf: taken) else { return } // io: ok HQ's own spool, once at launch
        for entry in HookSpool.replayable(HookSpool.entries(data)) {
            _ = AgentRouter.handle(JSON.data(["command": "hook", "args": entry.args]))
        }
    }

    func receive(_ event: HookEvent) {
        let now = event.at ?? Date.now
        lastHookEvent = now
        // A Claude that starts may run another Claude Code than the others (T-454).
        defer { if event.name == "SessionStart" { checkClaudeVersions() } }
        let known = session(event.sessionID)
        if let known, event.isStale(for: known.status) { return receiveStale(event, into: known) }
        let replaced = known == nil ? continued(by: event) : nil
        var item = known ?? newItem(for: event, replacing: replaced, now: now)
        if let held = heldTools[item.id] { item.heldTool = held }
        let waited = item.status.needsYou
        var live = item.live
        live.apply(event, now: now)
        item.live = live
        if let cwd = event.cwd, !cwd.isEmpty, cwd != item.cwd { item.cwd = cwd }
        let git = ["SessionStart", "Stop"].contains(event.name) || item.repo.isEmpty ? item.cwd : nil
        if let title = event.title { item.title = title }
        if item.firstPrompt == nil, let prompt = event.prompt?.trimmingCharacters(in: .whitespacesAndNewlines),
           !prompt.isEmpty, !prompt.hasPrefix("/") {
            item.firstPrompt = prompt.components(separatedBy: .newlines).first
        }
        if let path = event.transcriptPath { item.transcriptPath = path }
        // A /rename writes the transcript only: read again on each prompt and Stop, with the repository, off the main thread.
        readSessionFiles(item.id, git: git, transcript: ["UserPromptSubmit", "Stop"].contains(event.name) ? item.transcriptPath : nil)
        startReported(&item)
        if let pid = event.pid, let holder = pidHolder(pid, besides: item.id, continuing: replaced) {
            if pidClashes.insert(item.id).inserted {
                AppLog.write("\(item.id.prefix(8)) \(item.name): its event names pid \(pid), which \(holder.id.prefix(8)) \(holder.name) runs: it takes neither that pid nor its terminal", to: "sessions.log")
            }
        } else {
            if let pid = event.pid { item.pid = pid }
            if let tty = event.tty { item.tty = tty }
        }
        if let inGhostty = event.inGhostty { item.inGhostty = inGhostty }
        for url in event.pullRequests where !item.links.contains(url) { item.links.append(url) }
        if item.status.state == .ended {
            if item.closedAt == nil {
                item.closedAt = now
                endedAtLaunch(item.id)
            }
        } else if item.closedAt != nil {
            // Resumed, from HQ or from a terminal: back at the end of the grid.
            item.closedAt = nil
            item.order = nextGridOrder
        }
        // Done while its modal shows: nothing left unread.
        if event.name == "Stop", item.status.unread, modal == .session(item.id), NSApp.isActive {
            item.status.unread = false
        }
        // A tool call in a session already working moves only its last activity, and its tool, shown nowhere until it asks
        // for a permission: kept aside, nothing to store or redraw (T-986).
        if let stored = session(item.id) {
            var same = item
            same.status.lastActivity = stored.status.lastActivity
            if stored.status.state == .working, item.status.state == .working { same.heldTool = stored.heldTool }
            if same == stored {
                activity[item.id] = now
                heldTools[item.id] = item.heldTool == stored.heldTool ? nil : item.heldTool
            } else {
                activity[item.id] = nil
                heldTools[item.id] = nil
                put(item)
            }
        } else {
            put(item)
        }
        if let replaced { carryTasks(from: replaced.id, to: item.id) }
        if !prompts.isEmpty { endPrompts(after: event, of: item) }
        if !answerNotes.isEmpty { clearAnswerNote(after: event) }
        if unheld[item.id] != nil, !item.status.needsYou { unheld[item.id] = nil }
        if item.status.state == .ended, forgetIfEmpty(item.id) { return }
        watchTitle(of: item)
        TurnWatch.update(self)
        if item.status.needsYou, !waited { sessionBlocked(item.id) }
        // The user answered it: its ping waits no more (T-893). Another session's message or a task's notice isn't them.
        if event.name == "UserPromptSubmit", event.prompt.map({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") }) ?? true {
            readPings(of: item.id, by: "its next prompt")
        }
        // Done on the terminal the user looks at: read, once Ghostty says which it is, off the main thread.
        if event.name == "Stop", item.status.unread, item.tty != nil, setup.ghosttyAllowed, Ghostty.inFront { checkFocusedTerminal() }
        if let published = event.artifact { capture(published, from: item, at: event.at ?? .now) }
        if !event.pullRequests.isEmpty { pollGitHubSoon() }
        // After put: a process that already exited ends the stored session.
        if let pid = event.pid, event.name != "SessionEnd" { watch(pid) }
    }

    /// A replayed event older than what a live one already said: only what it adds, a PR or a published page.
    private func receiveStale(_ event: HookEvent, into stored: SessionItem) {
        var item = stored
        for url in event.pullRequests where !item.links.contains(url) { item.links.append(url) }
        put(item)
        if let published = event.artifact { capture(published, from: item, at: event.at ?? .now) }
        if !event.pullRequests.isEmpty { pollGitHubSoon() }
    }

    /// The session a new id continues after /clear: the latest one of the same process.
    private func continued(by event: HookEvent) -> SessionItem? {
        guard event.source == "clear", let pid = event.pid else { return nil }
        return sessions.filter { $0.pid == pid && $0.id != event.sessionID }.max { $0.status.since < $1.status.since }
    }

    /// A session HQ hasn't seen: at the end of the grid, with a face no open session shares. After /clear it takes the
    /// card of the session it continues: its place, face, name and PRs.
    private func newItem(for event: HookEvent, replacing replaced: SessionItem?, now: Date) -> SessionItem {
        // Its repository comes from `receive`, read off the main thread.
        var item = SessionItem(id: event.sessionID, status: SessionStatus(state: .idle, since: now), cwd: event.cwd ?? "",
                               repo: "", branch: "", origin: nil, started: now, order: nextGridOrder)
        item.faceSalt = faceSalt(for: item.id)
        if let replaced {
            item.order = replaced.order
            item.faceID = replaced.faceID ?? replaced.id
            item.faceSalt = replaced.faceSalt
            item.customName = replaced.customName
            item.renamed = replaced.renamed
            item.title = replaced.title
            item.firstPrompt = replaced.firstPrompt
            item.links = replaced.links
            item.parent = replaced.parent
            item.role = replaced.role
        }
        return item
    }

    /// After /clear: the new id takes the old one's place on its tasks not done, and leads the sessions it started.
    private func carryTasks(from old: SessionItem.ID, to new: SessionItem.ID) {
        for var child in sessions where child.parent == old {
            child.parent = new
            put(child)
        }
        let ids = tasks(of: old).filter { $0.status != .done }.map(\.id)
        guard !ids.isEmpty else { return }
        editTasks("Link Session") { tasks in
            for id in ids {
                guard let linked = tasks[id]?.sessions else { continue }
                tasks[id]?.sessions = linked.contains(new) ? linked.filter { $0 != old } : linked.map { $0 == old ? new : $0 }
            }
        }
    }

    /// Tasks that list a session and the one continuing it after /clear keep the later one only (T-758). After each vault read.
    func repairContinuedSessions() {
        let byID = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var repaired: [Int: [String]] = [:]
        for task in tasks where task.sessions.count > 1 {
            let kept = Set(Self.oneCardEach(task.sessions.compactMap { byID[$0] }).map(\.id))
            let sessions = task.sessions.filter { byID[$0] == nil || kept.contains($0) }
            if sessions != task.sessions { repaired[task.id] = sessions }
        }
        guard !repaired.isEmpty else { return }
        undoManager?.disableUndoRegistration()
        defer { undoManager?.enableUndoRegistration() }
        editTasks("Link Session") { tasks in
            for (id, sessions) in repaired { tasks[id]?.sessions = sessions }
        }
        AppLog.write("\(repaired.count) tasks listed a session and the one continuing it after /clear: kept the later one "
                     + "(\(repaired.keys.sorted().map { "T-\($0)" }.joined(separator: ", ")))", to: "sessions.log")
    }

    /// A new session's face, set apart from the open sessions' (`FaceSpec.salt(for:among:)`, T-293).
    func faceSalt(for id: String) -> Int {
        FaceSpec.salt(for: id, among: sessions.filter { $0.closedAt == nil && $0.id != id }.map(\.face), style: FaceChoice.style)
    }

    /// Settings › Appearance › Faces changed: every face draws again in the new style, cards, rows and menus alike.
    func refreshFaces() {
        sessions = sessions
    }

    /// Randomize Face in a session's menu (T-334): another face at random, whatever the open sessions wear. One Undo.
    func randomizeFace(_ id: String) {
        guard var item = session(id) else { return }
        let old = item.faceSalt
        var salt = old
        while salt == old { salt = Int.random(in: FaceSpec.tries...Int(Int32.max)) }
        item.faceSalt = salt
        put(item)
        registerUndo("Randomize Face") { model in
            guard var back = model.session(id) else { return }
            back.faceSalt = old
            model.put(back)
        }
    }

    var nextGridOrder: Double { (sessions.map(\.order).max() ?? 0) + 1 }

    /// A page the session published: linked to the session, and to its task when it works on exactly one; published again, dated again.
    func capture(_ published: PublishedArtifact, from session: SessionItem, at date: Date) {
        guard let url = URL(string: published.url) else { return }
        let file = published.file.map { $0.hasPrefix("/") || $0.hasPrefix("~") ? $0 : (session.cwd as NSString).appendingPathComponent($0) }
        // The page's own title, read off the main thread, wins over the one Claude gave.
        if let file {
            Task {
                guard let title = await Task.detached(priority: .userInitiated, operation: { PublishedArtifact.title(ofPage: file) }).value,
                      let index = artifacts.firstIndex(where: { $0.id == url }), artifacts[index].title != title else { return }
                artifacts[index].title = title
            }
        }
        let title = published.title
        if let index = artifacts.firstIndex(where: { $0.id == url }) {
            var known = artifacts[index]
            if file == nil, let title { known.title = title }
            known.published = max(known.published, date)
            if known != artifacts[index] { artifacts[index] = known }
            return
        }
        let name = title ?? file.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension } ?? url.lastPathComponent
        let worksOn = tasks(of: session.id)
        var artifact = ArtifactItem(id: url, title: name, session: session.id, published: date, tasks: worksOn.count == 1 ? [worksOn[0].id] : [])
        // A page for a task is in the task's project.
        artifact.project = project(ofTask: artifact.tasks.first)
        artifacts.append(artifact)
        adoptArtifactLinks(only: [url])
    }

    /// The artifact's own title, read from its page: what HQ lists it by.
    func setArtifactTitle(_ url: URL, _ title: String) {
        guard let index = artifacts.firstIndex(where: { $0.id == url }), artifacts[index].title != title else { return }
        artifacts[index].title = title
    }

    /// Remove from HQ on an artifact: its entry goes, the page stays on claude.ai; Undo brings it back.
    func removeArtifact(_ url: URL) {
        guard let index = artifacts.firstIndex(where: { $0.id == url }) else { return }
        let artifact = artifacts.remove(at: index)
        leaveModal { $0 == .artifact(url) }
        registerUndo("Remove from HQ") { model in
            if !model.artifacts.contains(where: { $0.id == url }) { model.artifacts.insert(artifact, at: min(index, model.artifacts.count)) }
            model.registerUndo("Remove from HQ") { $0.removeArtifact(url) }
        }
    }

    func put(_ item: SessionItem) {
        if !prompts.isEmpty { endPrompts(after: nil, of: item) }
        if let index = sessions.firstIndex(where: { $0.id == item.id }) {
            if sessions[index] != item {
                keepsStructure = sessions[index].structure == item.structure
                sessions[index] = item
            }
        } else {
            sessions.append(item)
        }
    }

    func session(_ id: String?) -> SessionItem? {
        guard let id else { return nil }
        if sessionIndexCache?.version != sessionsStructure {
            sessionIndexCache = (sessionsStructure, Dictionary(sessions.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first }))
        }
        // The index follows every change of the sessions: an id it lacks has no session.
        guard let index = sessionIndexCache?.index[id] else { return nil }
        if sessions.indices.contains(index), sessions[index].id == id { return sessions[index] }
        return sessions.first { $0.id == id }
    }

    /// A session by the start of its id, when only one matches.
    func session(prefix: String) -> SessionItem? {
        let found = sessions.filter { $0.id.hasPrefix(prefix.lowercased()) }
        return found.count == 1 ? found[0] : nil
    }

    /// The grid, in the user's order. A Claude outside Ghostty that hasn't had a prompt yet stays off it: the claude daemon
    /// starts spares around background sessions and kills them seconds later (T-354).
    var gridSessions: [SessionItem] {
        // Reading them makes the views that use the grid follow them.
        _ = (sessions.count, tasks.count)
        let versions = [sessionsStructure, tasksVersion]
        if let gridCache, gridCache.versions == versions { return gridCache.grid.compactMap { session($0) } }
        let grid = sessions.filter(isOpenCard).sorted { ($0.order, $0.started) < ($1.order, $1.started) }
        gridCache = (versions, grid.map(\.id))
        return grid
    }

    private func isOpenCard(_ item: SessionItem) -> Bool {
        item.onGrid && !(item.isRunning && !item.inGhostty && isEmptySession(item))
    }

    /// Sessions as teams: a session another one started sits under it (DESIGN.md §4).
    var sessionTree: SessionTree {
        _ = (sessions.count, tasks.count)
        let versions = [sessionsStructure, tasksVersion]
        if let sessionTreeCache, sessionTreeCache.versions == versions { return sessionTreeCache.tree }
        Self.sessionTreeBuilds += 1
        let tree = SessionTree(sessions.map { SessionTree.Node(id: $0.id, parent: $0.parent, order: $0.order, started: $0.started, open: isOpenCard($0)) })
        sessionTreeCache = (versions, tree)
        return tree
    }

    /// How many trees were built, for the self-test.
    static var sessionTreeBuilds = 0
    /// How many Closed Sessions lists were built, for the self-test.
    static var closedBuilds = 0

    /// The grid's cards: the top-level sessions, and a closed one while a session of its team is open, faded.
    var gridRoots: [SessionItem] {
        sessionTree.roots.compactMap { session($0) }
    }

    /// The sessions inside a team's card, depth first: open ones, and a closed one while one under it is open.
    func team(of id: SessionItem.ID, in tree: SessionTree? = nil) -> [(session: SessionItem, depth: Int)] {
        (tree ?? sessionTree).rows(under: id).compactMap { row in session(row.id).map { ($0, row.depth) } }
    }

    /// A role by its name, case ignored: nil when no note has it (deleted: its sessions lose the chip).
    func role(named name: String?) -> RoleItem? {
        name.flatMap { name in roles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } }
    }

    /// The session that started it, when it's still known.
    func parentSession(of id: SessionItem.ID) -> SessionItem? {
        session(sessionTree.parent(of: id))
    }

    /// The session a card or row shows now: itself while it runs, else the one continuing it after /clear. A drop or a
    /// menu holds the ids the page showed when it began; each move takes them through here when it runs.
    func currentID(of id: SessionItem.ID) -> SessionItem.ID {
        guard let item = session(id), !item.isRunning else { return id }
        return sessions.filter { $0.cardID == item.cardID && $0.isRunning && $0.started > item.started }.max { $0.started < $1.started }?.id ?? id
    }

    /// The session going on after /clear ended this one, nil while it runs or when nothing continues it.
    func continuing(_ id: SessionItem.ID) -> SessionItem? {
        let current = currentID(of: id)
        return current == id ? nil : session(current)
    }

    func currentPlace(_ place: SessionPlace) -> SessionPlace {
        SessionPlace(parent: place.parent.map(currentID), before: place.before.map(currentID), after: place.after.map(currentID))
    }

    /// Move Under and Make Root (nil): its place in a team, last among its new siblings; a new root right after the
    /// team it leaves. Never under itself or a session below it. False when nothing changed.
    @discardableResult
    func setParent(_ id: SessionItem.ID, to parent: SessionItem.ID?) -> Bool {
        let (id, parent) = (currentID(of: id), parent.map(currentID))
        let tree = sessionTree
        guard var item = session(id), tree.parent(of: id) != parent else { return false }
        if let parent, !tree.canMove(id, under: parent) { return false }
        let old = (parent: item.parent, order: item.order)
        item.parent = parent
        if let parent {
            item.order = (tree.children(of: parent).compactMap { session($0)?.order }.max() ?? 0) + 1
        } else {
            let roots = tree.roots
            let team = tree.root(of: id)
            let here = session(team)?.order ?? nextGridOrder
            let next = roots.firstIndex(of: team).flatMap { roots.indices.contains($0 + 1) ? session(roots[$0 + 1])?.order : nil }
            item.order = next.map { (here + $0) / 2 } ?? here + 1
        }
        put(item)
        registerUndo(parent == nil ? "Make Root" : "Move Under") { $0.restorePlace(id, parent: old.parent, order: old.order) }
        return true
    }

    private func restorePlace(_ id: SessionItem.ID, parent: SessionItem.ID?, order: Double) {
        guard var item = session(id) else { return }
        let current = (parent: item.parent, order: item.order)
        item.parent = parent
        item.order = order
        put(item)
        registerUndo(parent == nil ? "Make Root" : "Move Under") { $0.restorePlace(id, parent: current.parent, order: current.order) }
    }

    /// Whether a session can go to a place: never under itself or its own team, nor under an ended one it isn't under yet.
    func canPlace(_ id: SessionItem.ID, _ place: SessionPlace) -> Bool {
        let (id, place) = (currentID(of: id), currentPlace(place))
        guard session(id) != nil else { return false }
        guard let parent = place.parent else { return true }
        let tree = sessionTree
        return tree.canMove(id, under: parent) && (tree.parent(of: id) == parent || session(parent)?.isRunning == true)
    }

    /// A drop between cards or rows, Move Above or Below, a ⇧ arrow: the session goes under the place's parent (none: the
    /// grid), right before its `before`, else right after its `after`, else last; its new siblings take 1, 2, 3… in that
    /// order. One Undo step, named after the move. False when nothing changed.
    @discardableResult
    func placeSession(_ id: SessionItem.ID, at place: SessionPlace, name: String? = nil) -> Bool {
        let (id, place) = (currentID(of: id), currentPlace(place))
        guard canPlace(id, place) else { return false }
        let tree = sessionTree
        let from = tree.parent(of: id)
        let current = place.parent.map { tree.children(of: $0) } ?? tree.roots
        var siblings = current.filter { $0 != id }
        let index = place.before.flatMap { siblings.firstIndex(of: $0) }
            ?? place.after.flatMap { siblings.firstIndex(of: $0).map { $0 + 1 } } ?? siblings.count
        siblings.insert(id, at: index)
        guard from != place.parent || siblings != current else { return false }
        var old: [SessionItem.ID: SessionPlace.Kept] = [:]
        for (position, sibling) in siblings.enumerated() {
            guard var item = session(sibling) else { continue }
            old[sibling] = SessionPlace.Kept(parent: item.parent, order: item.order)
            item.order = Double(position + 1)
            if sibling == id { item.parent = place.parent }
            put(item)
        }
        let name = name ?? (from == place.parent ? "Move Session" : place.parent == nil ? "Make Root" : "Move Under")
        registerUndo(name) { $0.restorePlaces(old, name: name) }
        return true
    }

    private func restorePlaces(_ places: [SessionItem.ID: SessionPlace.Kept], name: String) {
        var current: [SessionItem.ID: SessionPlace.Kept] = [:]
        for (id, kept) in places {
            guard var item = session(id) else { continue }
            current[id] = SessionPlace.Kept(parent: item.parent, order: item.order)
            item.parent = kept.parent
            item.order = kept.order
            put(item)
        }
        registerUndo(name) { $0.restorePlaces(current, name: name) }
    }

    /// Its siblings as the page shows them: the cards (those the search leaves), or its parent's shown sessions.
    private func shownSiblings(of id: SessionItem.ID, in tree: SessionTree) -> [SessionItem.ID] {
        guard let parent = tree.parent(of: id) else { return shownRoots.map(\.id) }
        return tree.children(of: parent).filter(tree.isShown)
    }

    /// ⇧↑ ⇧↓ (DESIGN.md §5, Keys): a step among its siblings; past the first or last, out one level, above or below its
    /// parent, unless the key is held.
    @discardableResult
    func shiftSession(_ id: SessionItem.ID, by offset: Int, leavingParent: Bool = true) -> Bool {
        let tree = sessionTree
        let siblings = shownSiblings(of: id, in: tree)
        guard let index = siblings.firstIndex(of: id) else { return false }
        let name = offset < 0 ? "Move Up" : "Move Down"
        let parent = tree.parent(of: id)
        if siblings.indices.contains(index + offset) {
            let next = siblings[index + offset]
            return placeSession(id, at: offset < 0 ? SessionPlace(parent: parent, before: next) : SessionPlace(parent: parent, after: next), name: name)
        }
        guard leavingParent, let parent else { return false }
        let out = tree.parent(of: parent)
        return placeSession(id, at: offset < 0 ? SessionPlace(parent: out, before: parent) : SessionPlace(parent: out, after: parent), name: name)
    }

    /// ⇧→: under the sibling before it, last of its sessions; not under an ended one.
    @discardableResult
    func indentSession(_ id: SessionItem.ID) -> Bool {
        let siblings = shownSiblings(of: id, in: sessionTree)
        guard let index = siblings.firstIndex(of: id), index > 0, canDrop(id, on: siblings[index - 1]) else { return false }
        return placeSession(id, at: SessionPlace(parent: siblings[index - 1]), name: "Indent")
    }

    /// ⇧←: one level out, right after its parent.
    @discardableResult
    func outdentSession(_ id: SessionItem.ID) -> Bool {
        let tree = sessionTree
        guard let parent = tree.parent(of: id) else { return false }
        return placeSession(id, at: SessionPlace(parent: tree.parent(of: parent), after: parent), name: "Outdent")
    }

    /// A ⇧ arrow on the selected card or row, or its Session menu item: the session moves and stays selected; leaving the
    /// open team folds it, and joining a folded team opens it (DESIGN.md §5, Keys).
    func move(session id: SessionItem.ID, _ move: SessionMove, held: Bool = false) {
        if movesOnScreen(id) {
            if let target = cardTarget(id, move) { moveCard(id, to: target, move) }
        } else {
            switch move {
            case .up: shiftSession(id, by: -1, leavingParent: !held)
            case .down: shiftSession(id, by: 1, leavingParent: !held)
            case .right: if !held { indentSession(id) }
            case .left: if !held { outdentSession(id) }
            }
        }
        let root = sessionTree.root(of: id)
        if let open = openTeam, root != open { foldTeam() }
        if root != id, openTeam != root { openTeam = root }
        selectedSession = id
    }

    /// A card on two columns: its ⇧ arrows move it on screen, never under another (DESIGN.md §5, Keys).
    func movesOnScreen(_ id: SessionItem.ID) -> Bool {
        gridColumns > 1 && sessionTree.parent(of: id) == nil
    }

    /// Where a card moves on screen: the place left or right of it in its row, or of the card above or below it; from the
    /// row before a short last row, down goes last. Nil at an edge.
    private func cardTarget(_ id: SessionItem.ID, _ move: SessionMove) -> Int? {
        let cards = shownRoots.map(\.id), columns = max(gridColumns, 1)
        guard let index = cards.firstIndex(of: id) else { return nil }
        return switch move {
        case .left: index % columns > 0 ? index - 1 : nil
        case .right: index % columns < columns - 1 && index + 1 < cards.count ? index + 1 : nil
        case .up: index >= columns ? index - columns : nil
        case .down: index / columns < (cards.count - 1) / columns ? min(index + columns, cards.count - 1) : nil
        }
    }

    /// The card goes to the place of the card at `target` among the cards shown. One Undo step, named after the key.
    private func moveCard(_ id: SessionItem.ID, to target: Int, _ move: SessionMove) {
        let cards = shownRoots.map(\.id)
        guard let index = cards.firstIndex(of: id), cards.indices.contains(target), target != index else { return }
        let place = target < index ? SessionPlace(parent: nil, before: cards[target]) : SessionPlace(parent: nil, after: cards[target])
        let name = switch move {
        case .up: "Move Up"
        case .down: "Move Down"
        case .left: "Move Left"
        case .right: "Move Right"
        }
        placeSession(id, at: place, name: name)
    }

    /// What the Session menu's moves can do for a session: Move Up, Move Down, and ⇧→ ⇧←: Indent and Outdent, or on two
    /// columns a card's Move Right and Move Left.
    func sessionMoves(_ id: SessionItem.ID) -> (up: Bool, down: Bool, right: Bool, left: Bool) {
        if movesOnScreen(id) {
            return (cardTarget(id, .up) != nil, cardTarget(id, .down) != nil, cardTarget(id, .right) != nil, cardTarget(id, .left) != nil)
        }
        let tree = sessionTree
        let siblings = shownSiblings(of: id, in: tree)
        guard let index = siblings.firstIndex(of: id) else { return (false, false, false, false) }
        let out = tree.parent(of: id).map { canPlace(id, SessionPlace(parent: tree.parent(of: $0))) } ?? false
        return (index > 0 || out, index < siblings.count - 1 || out, index > 0 && canDrop(id, on: siblings[index - 1]), out)
    }

    /// A session with nothing in it: no prompt, no name or title, no link, no task. Nothing to resume either.
    func isEmptySession(_ item: SessionItem) -> Bool {
        item.customName == nil && (item.title ?? "").isEmpty && item.firstPrompt == nil && item.links.isEmpty && tasks(of: item.id).isEmpty
    }

    /// An empty session that ended leaves no record, in Closed Sessions or the store.
    func forgetIfEmpty(_ id: SessionItem.ID) -> Bool {
        guard let item = session(id), !item.isRunning, isEmptySession(item) else { return false }
        forget(id)
        return true
    }

    private func forget(_ id: SessionItem.ID) {
        titleWatchers.removeValue(forKey: id)?.cancel()
        backgroundHandles.removeValue(forKey: id)
        sessions.removeAll { $0.id == id }
    }

    /// Closed in the last 14 days, newest first; a closed parent still on the grid for its team isn't, nor a conversation
    /// before /clear (T-932).
    var closedSessions: [SessionItem] { closedLists.closed.compactMap { session($0) } }

    /// Conversations before /clear closed in the last 14 days, newest first: Closed Sessions shows them to a search only (T-932).
    var clearedSessions: [SessionItem] { closedLists.cleared.compactMap { session($0) } }

    private var closedLists: (closed: [SessionItem.ID], cleared: [SessionItem.ID]) {
        let versions = [sessionsStructure, tasksVersion]
        if closedCache?.versions != versions {
            let tree = sessionTree
            let latest = Dictionary(sessions.map { ($0.cardID, $0.started) }, uniquingKeysWith: max)
            var ended: [(id: SessionItem.ID, at: Date, continued: Bool)] = []
            for item in sessions {
                guard let at = item.closedAt, !tree.isShown(item.id) else { continue }
                ended.append((item.id, at, (latest[item.cardID] ?? .distantPast) > item.started))
            }
            ended.sort { $0.at > $1.at }
            closedCache = (versions, ended)
            Self.closedBuilds += 1
        }
        let recent = now.addingTimeInterval(-14 * 86_400)
        let shown = (closedCache?.ended ?? []).prefix { $0.at >= recent }
        return (shown.filter { !$0.continued }.map(\.id), shown.filter(\.continued).map(\.id))
    }

    /// Tasks a session works on.
    func tasks(of session: String) -> [TaskItem] {
        if sessionTasksCache?.version != tasksVersion {
            var index: [String: [Int]] = [:]
            for task in tasks { for id in Set(task.sessions) { index[id, default: []].append(task.id) } }
            sessionTasksCache = (tasksVersion, index)
        }
        return (sessionTasksCache?.tasks[session] ?? []).compactMap { task($0) }
    }

    /// The sessions on a task: open ones, then with `includeEnded` the ended ones, latest first.
    func sessions(on id: Int, includeEnded: Bool = false) -> [SessionItem] {
        var seen = Set<String>()
        let linked = (task(id)?.sessions ?? []).filter { seen.insert($0).inserted }
        return Self.openFirst(linked.compactMap { session($0) }, includeEnded: includeEnded)
    }

    /// Open sessions in their order, then the ended ones when asked, the latest to end first.
    /// Sessions by what matters most, for the one face a row shows: one that needs the user, one working, the latest
    /// active open one, then ended ones, latest first.
    func byImportance(_ sessions: [SessionItem]) -> [SessionItem] {
        func rank(_ item: SessionItem) -> Int { !item.isRunning ? 0 : item.waitsOnUser ? 3 : item.isWorking ? 2 : 1 }
        return sessions.sorted { (rank($0), lastActivity($0)) > (rank($1), lastActivity($1)) }
    }

    /// When a session last sent a hook event, tool calls kept aside included.
    func lastActivity(_ session: SessionItem) -> Date {
        max(activity[session.id] ?? .distantPast, session.status.lastActivity)
    }

    /// The tool calls kept aside go into the sessions: on the clock's tick, and before a save at quit.
    func settleActivity() {
        guard !activity.isEmpty else { return }
        let pending = activity
        activity = [:]
        for (id, date) in pending {
            guard var item = session(id), date > item.status.lastActivity else { continue }
            item.status.lastActivity = date
            put(item)
        }
    }

    static func openFirst(_ sessions: [SessionItem], includeEnded: Bool) -> [SessionItem] {
        let open = sessions.filter { $0.closedAt == nil }
        guard includeEnded else { return open }
        return open + oneCardEach(sessions).filter { $0.closedAt != nil }.sorted { ($0.closedAt ?? .distantPast) > ($1.closedAt ?? .distantPast) }
    }

    /// One entry per card: an ended session leaves a list that holds a later conversation of its card (after /clear).
    static func oneCardEach(_ sessions: [SessionItem]) -> [SessionItem] {
        sessions.filter { item in
            item.closedAt == nil || !sessions.contains { $0.id != item.id && $0.cardID == item.cardID && $0.started > item.started }
        }
    }

    // MARK: Processes

    /// Ends a session when its Claude exits, even without a SessionEnd.
    func watch(_ pid: Int32) {
        guard exitWatchers[pid] == nil else { return }
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { @Sendable [weak self] in
            MainActor.assumeIsolated { self?.processExited(pid) }
        }
        source.resume()
        exitWatchers[pid] = source
        if !ClaudeProcess.isRunningClaude(pid) { processExited(pid) }
    }

    func processExited(_ pid: Int32) {
        exitWatchers.removeValue(forKey: pid)?.cancel()
        let closing = closingTerminals.removeValue(forKey: pid)
        if let closing { closeTerminal(closing) }
        // Restart Session: the card keeps its place, its terminal gets `claude --resume` (T-454).
        let restart = sessionRestarts.removeValue(forKey: pid)
        let now = Date.now
        for var item in sessions where item.pid == pid {
            titleWatchers.removeValue(forKey: item.id)?.cancel()
            backgroundHandles.removeValue(forKey: item.id)
            backgroundTasks.removeValue(forKey: item.id)
            keptRunning.remove(item.id)
            if let path = item.transcriptPath { SessionFiles.endBackgroundTasks(path) }
            var live = item.live
            live.end(now)
            item.live = live
            item.pid = nil
            if item.closedAt == nil, restart?.id != item.id {
                item.closedAt = now
                if closing == nil { endedAtLaunch(item.id) }
            }
            put(item)
            if restart?.id != item.id { _ = forgetIfEmpty(item.id) }
        }
        if let restart { resumeAfterRestart(restart.id, tty: restart.tty) }
    }

    /// Ended sessions with nothing in them, as Claude's daemon left them before HQ forgot those: once the tasks are read,
    /// since a task linked to a session keeps it.
    func forgetEmptySessions() {
        for item in sessions where item.closedAt != nil { _ = forgetIfEmpty(item.id) }
    }

    /// A /rename writes only the transcript: while the session runs, HQ reads its title a moment after the file changes.
    func watchTitle(of item: SessionItem) {
        guard item.isRunning, let path = item.transcriptPath else {
            titleWatchers.removeValue(forKey: item.id)?.cancel()
            return
        }
        guard titleWatchers[item.id] == nil else { return }
        let descriptor = Darwin.open(path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .extend], queue: .main)
        let id = item.id
        source.setEventHandler { @Sendable [weak self] in
            MainActor.assumeIsolated { self?.transcriptChanged(id) }
        }
        source.setCancelHandler { Darwin.close(descriptor) }
        source.resume()
        titleWatchers[id] = source
    }

    /// Claude's title, and a /rename: a new /rename names the session, over a name HQ gave it or the user's earlier one.
    @discardableResult
    static func applyTitles(_ titles: TranscriptTitle.Titles, to item: inout SessionItem) -> Bool {
        var changed = false
        if let claude = titles.claude, claude != item.title {
            item.title = claude
            changed = true
        }
        if let renamed = titles.renamed, renamed != item.renamed {
            item.renamed = renamed
            item.customName = renamed
            changed = true
        }
        return changed
    }

    /// At launch: a /rename too far back for the end of a running session's transcript still names it; its last reply says
    /// its model, effort and context; the whole of it, its background tasks.
    func adoptRenames() {
        let paths = sessions.filter(\.isRunning).compactMap { item in item.transcriptPath.map { (item.id, $0) } }
        guard !paths.isEmpty else { return }
        Task.detached(priority: .utility) {
            let found = paths.map { id, path in (id, TranscriptTitle.lastRename(path), ClaudeModel.usage(path), SessionFiles.backgroundTasks(path)) }
            await MainActor.run { [weak self] in
                guard let self else { return }
                for (id, renamed, usage, running) in found {
                    backgroundTasks[id] = running
                    guard var item = self.session(id) else { continue }
                    let named = renamed.map { Self.applyTitles(.init(renamed: $0), to: &item) } ?? false
                    if Self.applyUsage(usage, to: &item) || named { self.put(item) }
                }
            }
        }
    }

    /// The model, effort and context its last reply shows (T-446, T-475).
    @discardableResult
    static func applyUsage(_ usage: ClaudeModel.Usage?, to item: inout SessionItem) -> Bool {
        guard let usage else { return false }
        let before = (item.model, item.effort, item.contextTokens)
        item.contextTokens = usage.contextTokens ?? item.contextTokens
        // HQ's own Model ▸ or Effort ▸ holds until a reply written after it.
        if let changed = item.runChangedAt {
            guard let at = usage.at, at > changed else { return before != (item.model, item.effort, item.contextTokens) }
            item.runChangedAt = nil
        }
        item.model = usage.model ?? item.model
        item.effort = usage.effort ?? item.effort
        return before != (item.model, item.effort, item.contextTokens)
    }

    /// The time between two reads of a transcript while Claude writes: shorter in the self-test.
    static var transcriptReadGap: TimeInterval = 1

    /// At most one read every `transcriptReadGap` while Claude writes.
    private func transcriptChanged(_ id: String) {
        guard titleReads.insert(id).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.transcriptReadGap) { [weak self] in
            guard let self else { return }
            titleReads.remove(id)
            guard let item = session(id), item.isRunning, let path = item.transcriptPath else {
                titleWatchers.removeValue(forKey: id)?.cancel()
                return
            }
            // Esc or Ctrl+C in the terminal: no Stop comes, the transcript says so.
            readSessionFiles(id, transcript: path, interrupt: true)
        }
    }

    /// At launch: sessions whose Claude still runs are watched, the others have ended.
    func reviveSessions() {
        // Sessions from before the grid had an order take one by age.
        if sessions.contains(where: { $0.order == 0 }) {
            for (index, item) in sessions.sorted(by: { $0.started < $1.started }).enumerated() where item.order == 0 {
                var placed = item
                placed.order = Double(index + 1)
                put(placed)
            }
        }
        // Open on the grid when HQ quit, its Claude gone now: Closed Sessions offers to reopen them (T-505).
        var gone: [SessionItem.ID] = []
        openAtLaunch = (Set(sessions.filter { $0.isRunning && $0.closedAt == nil }.map(\.id)), .now.addingTimeInterval(Self.launchSettle))
        for var item in sessions where item.isRunning {
            if let pid = item.pid, ClaudeProcess.isRunningClaude(pid) {
                watch(pid)
                watchTitle(of: item)
            } else if neverReported(item) {
                // HQ started it and its Claude never reported: nothing to resume. One just started may still report.
                if item.started < .now.addingTimeInterval(-60) { forget(item.id) }
            } else if item.pid != nil || item.status.state != .idle {
                if item.closedAt == nil { gone.append(item.id) }
                var live = item.live
                live.end(item.status.lastActivity)
                item.live = live
                item.pid = nil
                item.closedAt = item.closedAt ?? item.status.lastActivity
                put(item)
            }
        }
        offerReopen(gone)
        TurnWatch.update(self)
    }

    /// Saves a second after the last change: hook events come in bursts.
    func saveSessionsSoon() {
        guard sessionSave == nil else { return }
        sessionSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.saveSessionsNow()
        }
    }

    /// Off the main thread (T-683); `waitForSessionSave` waits for it.
    func saveSessionsNow() {
        sessionSave?.cancel()
        sessionSave = nil
        storage?.saveInBackground(sessions)
    }

    /// HQ quits, or a check reads the store: the session saves under way land first.
    func waitForSessionSave() {
        storage?.waitForSaves()
    }

    // MARK: The grid

    /// A card dragged to `index` of the grid's cards, the top-level sessions, as they show now. One Undo step.
    func moveSession(_ id: String, to index: Int) {
        var grid = gridRoots
        guard let from = grid.firstIndex(where: { $0.id == id }) else { return }
        let moving = grid.remove(at: from)
        let at = min(max(index > from ? index - 1 : index, 0), grid.count)
        guard at != from else { return }
        grid.insert(moving, at: at)
        let old = Dictionary(gridRoots.map { ($0.id, $0.order) }, uniquingKeysWith: { first, _ in first })
        for (position, item) in grid.enumerated() {
            var placed = item
            placed.order = Double(position + 1)
            put(placed)
        }
        registerUndo("Move Session") { model in model.restoreOrder(old) }
    }

    private func restoreOrder(_ orders: [String: Double]) {
        let current = Dictionary(orders.keys.compactMap { session($0) }.map { ($0.id, $0.order) }, uniquingKeysWith: { first, _ in first })
        for (id, order) in orders {
            guard var item = session(id) else { continue }
            item.order = order
            put(item)
        }
        registerUndo("Move Session") { $0.restoreOrder(current) }
    }

    /// Model › and Effort › reach a session that runs in a Ghostty terminal and waits for its next message: never one at
    /// work or asking something, where the keys would land in its queue or answer it (T-446).
    func canChangeRun(_ item: SessionItem) -> Bool {
        guard item.isRunning, item.inGhostty, item.tty != nil, backgroundHandles[item.id] == nil else { return false }
        return item.status.state == .idle || item.status.state == .done || item.status.state == .failed
    }

    /// /model or /effort typed in its terminal, its input emptied first as Close Session does; the card says it at once
    /// and its next reply confirms it.
    func changeRun(_ id: String, model picked: String? = nil, effort: String? = nil) {
        guard let item = session(id), canChangeRun(item) else { return }
        whenTheirs(item) { [weak self] in self?.typeRun(id, model: picked, effort: effort) }
    }

    private func typeRun(_ id: String, model picked: String?, effort: String?) {
        guard var item = session(id), canChangeRun(item), let tty = item.tty,
              let command = picked.map({ "/model \($0)" }) ?? effort.map({ "/effort \($0)" }) else { return }
        if let picked { item.model = picked }
        if let effort { item.effort = effort }
        item.runChangedAt = .now
        put(item)
        if Store.isOverridden { return ghosttyLog.append("clear the input, then type \(command) in \(tty)") }
        Task.detached {
            let typed = (try? Ghostty.type(command, tty: tty, clearing: true)) ?? false
            await MainActor.run { AppLog.write("\(command) in \(tty): \(typed ? "typed" : "no terminal")", to: "clicks.log") }
        }
    }

    /// Role ▸ (T-666): its role changed, and one line typed in its terminal while it waits for its next message, saying so
    /// and how to read the new role. Model and effort stay.
    func changeRole(_ id: String, to name: String?) {
        guard let item = session(id), canChangeRun(item), item.role != name else { return }
        whenTheirs(item) { [weak self] in self?.typeRole(id, to: name) }
    }

    private func typeRole(_ id: String, to name: String?) {
        guard var item = session(id), canChangeRun(item), let tty = item.tty, item.role != name else { return }
        let old = item.role
        item.role = name
        put(item)
        let message = Self.roleMessage(to: name, from: old)
        if Store.isOverridden { return ghosttyLog.append("clear the input, then type \(message) in \(tty)") }
        Task.detached {
            let typed = (try? Ghostty.type(message, tty: tty, clearing: true)) ?? false
            await MainActor.run { AppLog.write("role \(name ?? "none") in \(tty): \(typed ? "typed" : "no terminal")", to: "clicks.log") }
        }
    }

    /// One line: Return in Claude's input sends, so a second line would go as another message.
    nonisolated static func roleMessage(to name: String?, from old: String?) -> String {
        let was = old.map { " (it was \($0))" } ?? ""
        guard let name else { return "HQ removed your role\(was); your model and effort stay. Work without a role from now on." }
        return "HQ changed your role to \(name)\(was); your model and effort stay. Read your new role with `hq role show \(name)` and work by it from now on."
    }

    /// Close Session: /exit in its terminal, Escape first while it works, then the terminal closes once Claude has quit.
    /// One that waits on the user gets no keys: Return could answer its prompt, so HQ asks them to answer it first. One
    /// with background tasks running asks first, since quitting stops them; `force` closes it anyway (T-830). A
    /// background session is stopped (`claude stop`), its conversation kept; one HQ can reach neither way opens its modal,
    /// which says so. A card whose Claude isn't running closes at once.
    func closeSession(_ id: String, quietly: Bool = false, force: Bool = false) {
        guard let item = session(id) else { return }
        guard item.isRunning, !neverReported(item) else { return closeCard(id) }
        let known = backgroundHandles[id]
        let tty = item.tty
        if known == nil, tty != nil, case .waiting = item.status.state { return askToAnswerFirst(item) }
        if known == nil, tty != nil, !force, !quietly, let running = runningBackgroundTasks(id) {
            return askToStopBackground(item, running: running, restart: false)
        }
        if known == nil {
            whenTheirs(item, quietly: quietly) { [weak self] in if let now = self?.session(item.id) { self?.typeExit(now, quietly: quietly, force: force) } }
        } else {
            typeExit(item, quietly: quietly, force: force)
        }
    }

    /// Close Session's keys, or `claude stop` for a background session.
    private func typeExit(_ item: SessionItem, quietly: Bool, force: Bool) {
        let id = item.id, known = backgroundHandles[id], tty = item.tty
        let interrupting = item.status.state == .working || item.status.state == .compacting
        keptRunning.remove(id)
        if known == nil, let pid = item.pid, let tty { expectExit(pid, closing: tty) }
        if Store.isOverridden {
            ghosttyLog.append(known.map { "claude stop \($0)" } ?? "\(interrupting ? "escape, then " : "")clear the input, then type /exit in \(tty ?? "no terminal")")
            if known == nil, let pid = item.pid, let tty { afterExit(id, pid: pid, tty: tty, force: force, quietly: quietly) }
            return
        }
        Task {
            let result = await Task.detached { () -> Result<Closed, Ghostty.Failure> in
                do throws(Ghostty.Failure) {
                    if known == nil, let tty, try Ghostty.type("/exit", tty: tty, interrupting: interrupting, clearing: true) { return .success(.exited) }
                    guard let handle = known ?? Self.backgroundHandle(of: id, pid: item.pid) else { return .success(.unreachable) }
                    return .success(Self.claude(item.pid, ["stop", handle]) == nil ? .unreachable : .stopped(handle))
                } catch {
                    return .failure(error)
                }
            }.value
            AppLog.write("close \(item.name) on \(tty ?? "no terminal"): \(result)", to: "clicks.log")
            if (try? result.get()) != .exited, let pid = item.pid { closingTerminals.removeValue(forKey: pid) }
            ghostty {
                switch try result.get() {
                case .exited: if let pid = item.pid, let tty { self.afterExit(id, pid: pid, tty: tty, force: force, quietly: quietly) }
                case .stopped(let handle): self.backgroundHandles[id] = handle
                // From hq (quietly), nothing opens in front of the user: the log says it.
                case .unreachable: if !quietly, self.modal != .session(id) { self.open(.session(id)) }
                }
            }
        }
    }

    private enum Closed: Equatable, Sendable { case exited, stopped(String), unreachable }

    /// How long a closed session's terminal waits for its Claude to quit before it stays open for good.
    static var exitWait: Duration = .seconds(15)

    /// Its terminal closes once Claude quits, if it quits soon: a /exit that didn't take never closes the terminal later.
    private func expectExit(_ pid: Int32, closing tty: String) {
        closingTerminals[pid] = tty
        Task { [weak self] in
            try? await Task.sleep(for: Self.exitWait)
            if self?.closingTerminals[pid] == tty { self?.closingTerminals[pid] = nil }
        }
    }

    /// A session waiting on the user: Return could answer its prompt, so nothing is typed; its terminal, if they want it.
    private func askToAnswerFirst(_ item: SessionItem) {
        if Store.isOverridden { return ghosttyLog.append("ask answer first \(item.id)") }
        offerFocus(item.id, title: "“\(item.name)” waits on you",
                   detail: "\(item.reason ?? item.status.title). Closing it now would type into that prompt: answer it or press Esc in its terminal, then close it.")
    }

    // MARK: Background tasks (T-830)

    /// How long after /exit Claude has to quit before HQ takes it that Claude asks about its background work.
    static var quitWait: Duration = .seconds(3)
    /// How long after /exit a forced close waits for Claude's question before answering it.
    static var answerWait: Duration = .milliseconds(1500)
    /// Whether a pid still runs Claude; a test copy fakes it.
    static var claudeRuns: (Int32) -> Bool = { ClaudeProcess.isRunningClaude($0) }

    /// The background tasks a session's Claude runs, as its transcript says; nil for none.
    func runningBackgroundTasks(_ id: String) -> Int? {
        backgroundTasks[id].flatMap { $0 > 0 ? $0 : nil }
    }

    /// For an alert over several sessions: the ones with background tasks running, which `doing` ("closing") stops.
    func backgroundSentence(_ items: [SessionItem], _ doing: String) -> String {
        let busy = items.compactMap { item in runningBackgroundTasks(item.id).map { (item, $0) } }
        guard let (first, count) = busy.first else { return "" }
        if busy.count == 1 { return " “\(first.name)” has \(BackgroundTasks.phrase(count)) running: \(doing) stops \(count == 1 ? "it" : "them")." }
        return " \(busy.count) have background tasks running (\(busy.map { "“\($0.0.name)”" }.formatted(.list(type: .and)))): \(doing) stops them."
    }

    /// After /exit, while Claude would ask before stopping its background work ("1. Exit and stop tasks · 2. Stay"):
    /// forced, "1" answers it; else a Claude still running a moment later asked what the count missed, and the user
    /// decides; from hq, Esc keeps it running and the command says to add --force.
    func afterExit(_ id: String, pid: Int32, tty: String, force: Bool, quietly: Bool, restart: Bool = false) {
        Task { [weak self] in
            try? await Task.sleep(for: force ? Self.answerWait : Self.quitWait)
            guard let self, let item = session(id), item.pid == pid, Self.claudeRuns(pid) else { return }
            AppLog.write("\(id.prefix(8)) \(item.name): still running after /exit\(force ? ", answering 1" : quietly ? ", Esc" : ", asking")", to: "sessions.log")
            if force { return press(.text("1"), tty: tty) }
            if quietly {
                keptRunning.insert(id)
                closingTerminals[pid] = nil
                return press(.escape, tty: tty)
            }
            askToStopBackground(item, running: nil, restart: restart)
        }
    }

    /// Asks before stopping a session's background work: with its count before any key, or once its Claude asked
    /// (`running` nil), when the answer goes to Claude's question.
    func askToStopBackground(_ item: SessionItem, running: Int?, restart: Bool) {
        let id = item.id
        let verb = restart ? "Restart" : "Close"
        let yes = { [weak self] in
            guard let self else { return }
            if running == nil { return answerBackgroundQuestion(id, stop: true, restart: restart) }
            if restart { restartSession(id, force: true) } else { closeSession(id, force: true) }
        }
        let no = { [weak self] in if running == nil { self?.answerBackgroundQuestion(id, stop: false, restart: restart) } }
        if Store.isOverridden {
            return ghosttyLog.append("ask \(verb.lowercased()) anyway \(id): \(running.map(BackgroundTasks.phrase) ?? "still running")")
        }
        let alert = NSAlert()
        alert.messageText = running.map { "“\(item.name)” has \(BackgroundTasks.phrase($0)) running. \(verb) anyway?" }
            ?? "“\(item.name)” is still running background work. \(verb) anyway?"
        let quits = restart ? "Its Claude stops them as it quits, then resumes its conversation." : "Its Claude stops them as it quits; its conversation stays, to resume."
        alert.informativeText = running == nil
            ? "Its Claude didn't quit: it asks before stopping its background work. \(verb) Anyway stops it; Cancel leaves it running."
            : quits
        alert.addButton(withTitle: "\(verb) Anyway")
        alert.addButton(withTitle: "Cancel")
        let finish = { (response: NSApplication.ModalResponse) in response == .alertFirstButtonReturn ? yes() : no() }
        if let window = window.map({ $0.attachedSheet ?? $0 }) {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }

    /// The answer to Claude's question about its background work: "1" stops it and quits, Esc stays.
    func answerBackgroundQuestion(_ id: String, stop: Bool, restart: Bool) {
        guard let item = session(id), item.pid != nil, item.tty != nil else { return }
        whenTheirs(item) { [weak self] in self?.typeAnswer(id, stop: stop, restart: restart) }
    }

    private func typeAnswer(_ id: String, stop: Bool, restart: Bool) {
        guard var item = session(id), let pid = item.pid, let tty = item.tty else { return }
        if stop, restart {
            sessionRestarts[pid] = (id, tty)
            item.restarting = true
            put(item)
        } else if stop {
            expectExit(pid, closing: tty)
        } else if restart {
            sessionRestarts[pid] = nil
            item.restarting = false
            put(item)
        } else {
            closingTerminals[pid] = nil
        }
        press(stop ? .text("1") : .escape, tty: tty)
    }

    /// A key in a session's terminal, without Return.
    private func press(_ key: Ghostty.Key, tty: String) {
        let name = switch key { case .text(let text): text; case .escape: "escape" }
        if Store.isOverridden { return ghosttyLog.append("press \(name) in \(tty)") }
        Task {
            let result = await Task.detached { () -> Result<Bool, Ghostty.Failure> in
                do throws(Ghostty.Failure) { return .success(try Ghostty.press(key, tty: tty)) } catch { return .failure(error) }
            }.value
            AppLog.write("press \(name) in \(tty): \(result)", to: "clicks.log")
            ghostty { _ = try result.get() }
        }
    }

    /// A card whose Claude isn't running: one that never reported has nothing to resume and goes; an ended one leaves the grid.
    private func closeCard(_ id: SessionItem.ID) {
        guard var item = session(id), item.closedAt == nil else { return }
        if neverReported(item) { return forget(id) }
        var live = item.live
        live.end(.now)
        item.live = live
        item.pid = nil
        item.closedAt = .now
        put(item)
        _ = forgetIfEmpty(id)
    }

    /// A card HQ started whose Claude never sent an event: no process, no transcript.
    func neverReported(_ item: SessionItem) -> Bool {
        item.pid == nil && item.transcriptPath == nil
    }

    /// Where a click on a running session took it: its terminal, the tab that shows a background session, its modal for a
    /// background session no tab shows, or its modal for one HQ can't reach.
    private enum Reached: Equatable, Sendable { case terminal, shown(handle: String, tty: String), background(handle: String), nowhere }

    /// A session's handle when it runs in the background, from `claude agents`: off the main thread.
    nonisolated static func backgroundHandle(of id: String, pid: Int32?) -> String? {
        claude(pid, ["agents", "--json"]).flatMap { BackgroundSession.handle(of: id, agents: $0) }
    }

    /// A running session Ghostty doesn't have: whether it runs in the background, for its modal.
    func learnBackground(_ id: SessionItem.ID) {
        guard let item = session(id), item.isRunning, !item.inGhostty, backgroundHandles[id] == nil, !Store.isOverridden else { return }
        Task {
            if let handle = await Task.detached(operation: { Self.backgroundHandle(of: id, pid: item.pid) }).value { backgroundHandles[id] = handle }
        }
    }

    /// What `claude` printed, run as the session's own Claude (else the one on the user's path); nil when it failed.
    nonisolated private static func claude(_ pid: Int32?, _ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: pid.flatMap(ClaudeProcess.path(of:)) ?? URL.homeDirectory.appending(path: ".local/bin/claude").path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }

    // MARK: Ghostty

    /// The terminal a closed session ran in, once its shell is back at the prompt.
    private func closeTerminal(_ tty: String) {
        if Store.isOverridden {
            ghosttyLog.append("close \(tty)")
            return
        }
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            let result = await Task.detached { () -> Result<Bool, Ghostty.Failure> in
                do throws(Ghostty.Failure) { return .success(try Ghostty.close(tty: tty)) } catch { return .failure(error) }
            }.value
            ghostty { _ = try result.get() }
        }
    }

    /// Double-click, Return, Open in Ghostty: its terminal forward, or a resume.
    func open(_ id: SessionItem.ID) {
        guard let item = session(id) else { return }
        markSessionSeen(id)
        guard item.isRunning else {
            resume(id)
            return
        }
        // Not in a terminal HQ knows, or not found in Ghostty: its modal says where it runs. Nothing starts.
        guard let tty = item.tty else { return open(.session(id)) }
        // A background session has no terminal of its own: the Ghostty tab that shows it comes forward, the only one titled
        // with its name that runs Claude (Claude's agent view titles it so), whichever session owns that tab. HQ never
        // opens one: without such a tab, its modal says where it runs.
        let known = backgroundHandles[id]
        if Store.isOverridden {
            ghosttyLog.append(known.map { _ in "focus the tab titled \(item.name)" } ?? "focus \(tty)")
            return
        }
        Task {
            let result = await Task.detached { () -> Result<Reached, Ghostty.Failure> in
                do throws(Ghostty.Failure) {
                    if known == nil, try Ghostty.focus(tty: tty) { return .success(.terminal) }
                    guard let handle = known ?? Self.backgroundHandle(of: id, pid: item.pid) else { return .success(.nowhere) }
                    if let shown = BackgroundSession.terminal(showing: item.name, among: try Ghostty.terminals(),
                                                              runsClaude: ClaudeProcess.runsClaude(tty:)),
                       try Ghostty.focus(tty: shown) {
                        return .success(.shown(handle: handle, tty: shown))
                    }
                    return .success(.background(handle: handle))
                } catch {
                    return .failure(error)
                }
            }.value
            AppLog.write("focus \(item.name) (\(item.status.state)) on \(tty): \(result)", to: "clicks.log")
            ghostty {
                switch try result.get() {
                case .terminal: self.setInGhostty(id, true)
                case .shown(let handle, _):
                    self.backgroundHandles[id] = handle
                    self.setInGhostty(id, false)
                case .background(let handle):
                    self.backgroundHandles[id] = handle
                    fallthrough
                case .nowhere:
                    self.setInGhostty(id, false)
                    if self.modal != .session(id) { self.open(.session(id)) }
                }
            }
        }
    }

    /// A click on a face: a running session comes forward in Ghostty, even with a prompt HQ holds (its state capsule
    /// answers); an ended one asks before it resumes.
    func openFace(_ id: SessionItem.ID) {
        guard let item = session(id) else { return }
        guard !item.isRunning else { return open(id) }
        if Store.isOverridden {
            ghosttyLog.append("ask resume \(id)")
            return
        }
        let alert = NSAlert()
        alert.messageText = "Resume “\(item.name)”?"
        alert.informativeText = "It ended \(Elapsed.short(from: item.status.since, to: .now)) ago. Resume opens a Ghostty tab running claude --resume in \(item.cwd)."
        alert.addButton(withTitle: "Resume")
        alert.addButton(withTitle: "Cancel")
        let finish = { [weak self] (response: NSApplication.ModalResponse) in
            if response == .alertFirstButtonReturn { self?.open(id) }
        }
        if let window = window.map({ $0.attachedSheet ?? $0 }) {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }

    /// Done and new until the user looks: opening it or its modal, or watching its terminal.
    // MARK: The terminal the user looks at

    /// While Ghostty is in front, the terminal the user looks at, every few seconds: a done session on it is read (DESIGN.md §11).
    /// Only with the Automation grant, and only while a done session waits unread on a terminal.
    func watchGhosttyFocus() {
        guard !Store.isOverridden, activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let ghostty = app?.bundleIdentifier == Ghostty.bundleID
            MainActor.assumeIsolated { self?.ghosttyInFront(ghostty) }
        }
    }

    private func ghosttyInFront(_ front: Bool) {
        focusTimer?.invalidate()
        focusTimer = nil
        guard front, setup.ghosttyAllowed else { return }
        checkFocusedTerminal()
        let timer = Timer(timeInterval: 2.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkFocusedTerminal() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        focusTimer = timer
    }

    private func checkFocusedTerminal() {
        guard !focusChecking, terminalLookMatters else { return }
        focusChecking = true
        Task { [weak self] in
            let tty = await Task.detached { try? Ghostty.focusedTTY() }.value
            self?.focusChecking = false
            if let tty { self?.lookedAt(tty: tty) }
        }
    }

    /// A look at a terminal would change something: a card blinks, a done session waits unread, or a session has unread pings.
    var terminalLookMatters: Bool {
        sessions.contains { $0.tty != nil && (blinks($0) || $0.status.isNew || !unreadPings(of: $0.id).isEmpty) }
    }

    /// The user looks at the terminal on `tty`: its card stops blinking, a done session there is read and so are its pings (T-697).
    /// One waiting for an answer stays orange.
    func lookedAt(tty: String) {
        for session in sessions where session.tty == tty {
            acknowledge(session.id)
            if session.status.isNew { markSessionSeen(session.id) }
            for ping in unreadPings(of: session.id) { markRead(ping.id, by: "a look at its terminal") }
        }
    }

    /// A card blinks while its session needs the user or pinged them, until the user clicks it, opens it or looks at its terminal.
    func blinks(_ session: SessionItem) -> Bool {
        guard session.isRunning else { return false }
        guard let since = session.status.needsYou ? session.status.since : session.ping?.at else { return false }
        return (seen["blink:\(session.id)"] ?? .distantPast) < since
    }

    /// The user saw the card: it stops blinking until the session's next state.
    func acknowledge(_ id: SessionItem.ID) {
        guard let item = session(id), blinks(item) else { return }
        seen["blink:\(id)"] = .now
    }

    func markSessionSeen(_ id: SessionItem.ID) {
        acknowledge(id)
        guard var item = session(id), item.status.unread else { return }
        item.status.unread = false
        put(item)
    }

    /// A new Ghostty tab running `claude --resume`, in the session's directory and its parent's Ghostty window when that one
    /// runs there; a top-level card joins the end of the grid, a team's session keeps its place in the team.
    func resume(_ id: SessionItem.ID, behind: Bool = false) {
        guard var item = session(id), !item.isRunning else { return }
        let before = (closedAt: item.closedAt, order: item.order)
        let parent = parentSession(of: id)?.id
        item.closedAt = nil
        item.startTrouble = nil
        item.startedBySession = behind
        if parent == nil { item.order = nextGridOrder }
        put(item)
        // No tab: the card goes back where it was.
        newTab(in: item.cwd, command: item.resumeCommand, beside: windowTTY(forChildOf: parent), behind: behind) { [weak self] started, opened in
            if started { self?.awaitStart(id, opened: opened, typing: Self.typing(item.resumeCommand, in: item.cwd)) }
            guard !started, var back = self?.session(id), !back.isRunning else { return }
            (back.closedAt, back.order) = before
            self?.put(back)
        }
    }

    /// Start a session: a Ghostty tab running Claude with an id and a name HQ gives it, its first
    /// message read from a file so any shell takes it whole. Linked to the task it starts for.
    @discardableResult
    func startSession(named name: String, in directory: String, task taskID: Int? = nil, pullRequest: String? = nil, message: String = "",
                      parent: SessionItem.ID? = nil, role: String? = nil, history: SessionItem.ID? = nil, model: String? = nil,
                      effort: String? = nil, project: String? = nil, behind: Bool = false,
                      done: @escaping (Bool) -> Void = { _ in }) -> SessionItem.ID {
        let id = UUID().uuidString.lowercased()
        var item = newSession(id, named: name, in: directory)
        item.project = project
        // A review session shows on its PR from the start.
        if let pullRequest { item.links.append(pullRequest) }
        item.parent = session(parent)?.id
        item.role = role
        // Its card says what it starts on until its first reply: what it was asked for, else Claude Code's own (T-930).
        if model == nil || effort == nil { readClaudeDefaults() }
        (item.model, item.effort) = (model ?? claudeDefaults.model, effort ?? claudeDefaults.effort)
        item.startRequest = StartRequest(name: name, directory: directory, task: taskID, pullRequest: pullRequest, message: message, parent: parent,
                                         role: role, history: history, model: model, effort: effort)
        item.startedBySession = behind
        put(item)
        if let taskID, task(taskID) != nil { link(task: taskID, session: id) }
        var command = "claude --session-id \(id) --name \(Self.shellQuoted(name))"
        // History from another session: its conversation so far, as Claude's fork.
        if let history = session(history)?.id { command = "claude --resume \(history) --fork-session --session-id \(id) --name \(Self.shellQuoted(name))" }
        // Its model and effort, else Claude Code's own (T-446).
        if let model { command += " --model \(Self.shellQuoted(model))" }
        if let effort { command += " --effort \(Self.shellQuoted(effort))" }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, let file = writePrompt(text, id: id) {
            command += " \"$(cat \(Self.shellQuoted(file.path)))\""
        }
        newTab(in: directory, command: command, beside: windowTTY(forChildOf: item.parent), behind: behind) { [weak self] started, opened in
            if started { self?.awaitStart(id, opened: opened, typing: Self.typing(command, in: directory)) } else { self?.sessions.removeAll { $0.id == id } }
            done(started)
        }
        return id
    }

    /// Where a session started under `parent` opens: the tty of the parent's Ghostty terminal, whose window gets its tab;
    /// nil for a new tab in the front window (no parent, or one that isn't running in Ghostty).
    func windowTTY(forChildOf parent: SessionItem.ID?) -> String? {
        guard let item = session(parent), item.isRunning, item.inGhostty else { return nil }
        return item.tty
    }

    /// A session HQ starts, before Claude reports it: at the end of the grid, with a face no open session shares.
    private func newSession(_ id: SessionItem.ID, named name: String, in directory: String) -> SessionItem {
        var item = SessionItem(id: id, customName: name, status: SessionStatus(state: .idle, since: .now), cwd: directory,
                               repo: "", branch: "", origin: nil, started: .now, order: nextGridOrder)
        readSessionFiles(id, git: directory)
        item.faceSalt = faceSalt(for: id)
        return item
    }

    /// `~/Library/Application Support/HQ/Prompts/<id>.md`, read by the shell when Claude starts.
    private func writePrompt(_ text: String, id: String) -> URL? {
        let dir = Store.directory.appending(path: "Prompts", directoryHint: .isDirectory)
        let file = dir.appending(path: "\(id).md")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file, options: .atomic)
            return file
        } catch {
            NSSound.beep()
            AppLog.write("couldn't write \(file.path): \(error)", to: "sessions.log")
            return nil
        }
    }

    /// A task's first message: the task holds the context, not the chat that started it.
    static func taskPrompt(_ task: TaskItem) -> String {
        "Work on HQ task \(task.key), \(task.title). Start with `hq task show \(task.key)`: its description holds the context. "
            + "Move it to doing and keep it current as the hq skill says."
    }

    /// A review's first message.
    static func reviewPrompt(_ item: GitHubItem) -> String {
        "Review PR \(item.url) (\(item.title)). Read it with `gh pr view \(item.number) --repo \(item.repo)` and its diff, "
            + "then tell me what you think before posting anything."
    }

    /// One shell word for fish, zsh and bash alike: single quotes, with none inside.
    nonisolated static func shellQuoted(_ text: String) -> String {
        let clean = text.replacingOccurrences(of: "'", with: "’").replacingOccurrences(of: "\\", with: "/")
            .components(separatedBy: .newlines).joined(separator: " ")
        return "'\(clean)'"
    }

    /// `command` typed in a new tab once its shell is at its prompt: Ghostty and the wait run off the main thread.
    private func newTab(in directory: String, command: String, beside tty: String? = nil, behind: Bool, done: @escaping (Bool, Ghostty.Opened?) -> Void) {
        if Store.isOverridden {
            ghosttyLog.append("new tab \(tty.map { "in the window of \($0), " } ?? "")in \(directory): \(command)\(behind ? " (behind)" : "")")
            done(!ghosttyFails, Self.newTabTTYInTest.map { Ghostty.Opened(tty: $0, waited: 0, atPrompt: true) })
            if ghosttyFails { problem = .ghosttyUnreachable }
            return
        }
        let typing = Self.typing(command, in: directory)
        Task {
            let outcome = await Task.detached { () -> Result<Ghostty.Opened?, Ghostty.Failure> in
                do throws(Ghostty.Failure) {
                    return .success(try Ghostty.newTab(in: directory, typing: typing, beside: tty, behind: behind))
                } catch {
                    return .failure(error)
                }
            }.value
            ghostty { if case .failure(let failure) = outcome { throw failure } }
            if case .success(let made) = outcome { done(true, made) } else { done(false, nil) }
        }
    }

    // MARK: A start that doesn't report (T-507)

    /// Seconds a tab HQ opened has for its Claude to report.
    static var startDeadline: TimeInterval = Store.isOverridden ? 600 : 30
    /// A test copy's answer to "does Claude run on its terminal?".
    static var claudeRunsInTest = false
    /// The tty a test copy's new tab gets, nil by default.
    static var newTabTTYInTest: String?

    /// The tab HQ opened for a session (its tty, nil when Ghostty didn't say) and what started it there, typed once more
    /// at the deadline; nil once typed again.
    struct StartWatch {
        let tty: String?
        var typing: String?
    }

    /// The text that starts a session in a shell in any folder.
    static func typing(_ command: String, in directory: String) -> String {
        "cd \(shellQuoted((directory as NSString).expandingTildeInPath)) && \(command)"
    }

    /// A tab HQ opened and typed its command in: how long its shell took to reach its prompt goes in sessions.log.
    func awaitStart(_ id: SessionItem.ID, opened: Ghostty.Opened?, typing: String) {
        let prompt = opened.map { opened in
            opened.atPrompt ? String(format: ", its shell at its prompt in %.1f s", opened.waited)
                : String(format: ", its shell not at its prompt in %.0f s, its command typed anyway", opened.waited)
        }
        awaitStart(id, tty: opened?.tty, typing: typing, prompt: prompt ?? "")
    }

    /// HQ opened its tab on `tty`: its Claude has `startDeadline` to report, else it didn't start, or runs without reporting.
    /// The card takes that tty: a resume's old one was its previous tab's (T-1000).
    /// `typing`: what started it, typed once more at the deadline when no Claude runs there (a loaded machine can lose it).
    func awaitStart(_ id: SessionItem.ID, tty: String?, typing: String? = nil, prompt: String = "") {
        guard var item = session(id) else { return }
        startWatches[id] = StartWatch(tty: tty, typing: typing)
        let since = Date.now
        item.awaitingStart = since
        item.tty = tty
        put(item)
        AppLog.write("\(id.prefix(8)) \(item.name): its tab opened\(tty.map { " on \($0)" } ?? "")\(prompt), waiting for Claude", to: "sessions.log")
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.startDeadline))
            await self?.judgeStart(id, since: since)
        }
    }

    private func judgeStart(_ id: SessionItem.ID, since: Date) async {
        guard session(id)?.awaitingStart == since, let watch = startWatches[id] else { return }
        let tty = watch.tty ?? ""
        let runs = Store.isOverridden ? Self.claudeRunsInTest : await Task.detached { Self.claudeRuns(on: tty) }.value
        guard var item = session(id), item.awaitingStart == since else { return }
        if !runs, let typing = watch.typing, !tty.isEmpty {
            if let other = sessions.first(where: { $0.id != id && $0.isRunning && $0.closedAt == nil && $0.tty == tty }) {
                AppLog.write("\(id.prefix(8)) \(item.name): no Claude on \(tty) \(Int(Self.startDeadline)) s after its tab opened, "
                             + "typed nothing: \(other.id.prefix(8)) \(other.name) runs there", to: "sessions.log")
            } else {
                AppLog.write("\(id.prefix(8)) \(item.name): no Claude on \(tty) \(Int(Self.startDeadline)) s after its tab opened, its command typed again", to: "sessions.log")
                typeAgain(typing, tty: tty)
                return awaitStart(id, tty: tty)
            }
        }
        startWatches[id] = nil
        let trouble: StartTrouble = runs ? .notReporting : .didntStart
        item.awaitingStart = nil
        item.startTrouble = trouble
        put(item)
        AppLog.write("\(id.prefix(8)) \(item.name): \(trouble.because), \(Int(Self.startDeadline)) s after its command was typed", to: "sessions.log")
        // Its card says it (red); a banner when the user started it (T-893: no row).
        guard !item.startedBySession else { return }
        let then = trouble == .didntStart ? "Start Again from its card." : "Close it from its card."
        postBanner(sessionBanner(item, id: "start-\(id)", body: trouble.because.prefix(1).uppercased() + trouble.because.dropFirst() + ". " + then))
    }

    /// The shell's line emptied (Control-C), then `text` and Return.
    private func typeAgain(_ text: String, tty: String) {
        if Store.isOverridden { return ghosttyLog.append("type again \(text) in \(tty)") }
        Task {
            let typed = await Task.detached { () -> Result<Bool, Ghostty.Failure> in
                do throws(Ghostty.Failure) { return .success(try Ghostty.type(text, tty: tty, clearing: true)) } catch { return .failure(error) }
            }.value
            ghostty { if case .failure(let failure) = typed { throw failure } }
        }
    }

    /// A `claude` process runs on the terminal `tty` (/dev/ttys012): off the main thread.
    nonisolated static func claudeRuns(on tty: String) -> Bool {
        guard tty.hasPrefix("/dev/") else { return false }
        let ps = Process()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-t", String(tty.dropFirst(5)), "-o", "comm="]
        let pipe = Pipe()
        ps.standardOutput = pipe
        ps.standardError = FileHandle.nullDevice
        guard (try? ps.run()) != nil else { return false }
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        ps.waitUntilExit()
        return out.split(separator: "\n").contains { ($0 as Substring).split(separator: "/").last?.hasPrefix("claude") == true }
    }

    /// A session that reported: whatever HQ judged of its start no longer holds.
    func startReported(_ item: inout SessionItem) {
        guard item.awaitingStart != nil || item.startTrouble != nil || item.restarting else { return }
        item.restarting = false
        let after = item.awaitingStart.map { String(format: " %.1f s after its tab opened", Date.now.timeIntervalSince($0)) } ?? ", late"
        AppLog.write("\(item.id.prefix(8)) \(item.name): Claude reported\(after)", to: "sessions.log")
        item.awaitingStart = nil
        item.startTrouble = nil
        startWatches[item.id] = nil
    }

    /// Start Again on a session that didn't start: a fresh tab as it was asked for, its card replaced; a resume, resumed again.
    func startAgain(_ id: SessionItem.ID) {
        guard let item = session(id), item.startTrouble == .didntStart else { return }
        guard let ask = item.startRequest else { return resume(id, behind: item.startedBySession) }
        forget(id)
        startSession(named: ask.name, in: ask.directory, task: ask.task, pullRequest: ask.pullRequest, message: ask.message, parent: ask.parent,
                     role: ask.role, history: ask.history, model: ask.model, effort: ask.effort, behind: item.startedBySession)
    }

    /// Folders for Start a session: the project's own, the task's sessions', the project's sessions', then recent ones.
    func recentDirectories(for taskID: Int? = nil) -> [String] {
        let byActivity = sessions.sorted { lastActivity($0) > lastActivity($1) }
        let task = task(taskID)
        let project = project(ofTask: taskID)
        let ofTask = task.map { task in byActivity.filter { task.sessions.contains($0.id) } } ?? []
        let ofProject = project.map { project in
            byActivity.filter { session in tasks(of: session.id).contains { $0.project == project } }
        } ?? []
        let linked = project.flatMap { links(of: $0).folder }.map { [($0 as NSString).expandingTildeInPath] } ?? []
        var seen = Set<String>()
        return (linked + (ofTask + ofProject + byActivity).map(\.cwd)).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(8).map { $0 }
    }

    /// A local clone of a repository, from the sessions that ran in one.
    func clone(of repo: String) -> String? {
        sessions.sorted { lastActivity($0) > lastActivity($1) }
            .first { $0.origin?.caseInsensitiveCompare(repo) == .orderedSame }?.cwd
    }

    private func setInGhostty(_ id: SessionItem.ID, _ found: Bool) {
        guard var item = session(id), item.inGhostty != found else { return }
        item.inGhostty = found
        put(item)
    }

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

    // MARK: Editing

    /// Rename: the user's name, or Claude's again when empty.
    func renameSession(_ id: SessionItem.ID, to name: String) {
        guard var item = session(id) else { return }
        let old = item.customName
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let new: String? = trimmed.isEmpty || trimmed == item.title ? nil : trimmed
        guard new != old else { return }
        item.customName = new
        put(item)
        registerUndo("Rename Session") { $0.renameSession(id, to: old ?? "") }
    }

    /// What a Claude session learns at its start, on resume, after a compact and after /clear (PLAN.md §7): what it works
    /// on, who started it, how to keep HQ current, then its role's text, the whole never past what a hook can add.
    func startContext(_ id: SessionItem.ID) -> String {
        var lines: [String] = []
        let mine = tasks(of: id)
        if mine.isEmpty {
            lines.append("HQ tracks this session. It works on no task yet: `hq ctx` shows what is doing in its project.")
        } else {
            lines.append("HQ tracks this session. It works on: " + mine.prefix(5).map { "\($0.key) \($0.title) (\($0.status.rawValue))" }.joined(separator: "; ") + ".")
            // A reminder that came back on one of its tasks: the session sent to it should see why.
            let keys = Set(mine.map { ModalRoute.task($0.id).selectionKey })
            for reminder in notices.filter({ $0.kind == .reminder && $0.readAt == nil && ($0.dueAt ?? .distantFuture) <= now && $0.links.contains(where: keys.contains) }).prefix(3) {
                lines.append("A reminder is due on it: \(reminder.text)")
            }
        }
        // Its team: the session that started it, which it reports to, and the ones it started.
        if let parent = parentSession(of: id) {
            let role = role(named: parent.role).map { " (\($0.name))" } ?? ""
            lines.append(parent.closedAt == nil
                         ? "The session “\(parent.name)”\(role) started this one: this session reports to it. Message it with SendMessage, to “\(parent.name)”."
                         : "The session “\(parent.name)”\(role) started this one; it has ended.")
        }
        let team = sessionTree.rows(under: id).filter { session($0.id)?.closedAt == nil }.count
        if team > 0 {
            lines.append("This session started \(team == 1 ? "1 session that reports" : "\(team) sessions that report") to it: `hq ctx` lists them with their state and task.")
        }
        lines.append("Load the hq skill before you change a task or notify the user, and hq-files before you write a note. "
                     + "Artifacts you publish land in HQ on their own.")
        let text = lines.joined(separator: "\n")
        guard let role = role(named: session(id)?.role) else { return text }
        let summary = role.line.isEmpty ? role.name : "\(role.name): \(role.line)"
        let head = "\n\nThis session's role is \(summary)\(summary.last.map { ".!?".contains($0) } == true ? "" : ".") Its text, from HQ:\n\n"
        let cut = "\n\n[HQ cut the role's text here: Claude Code takes \(Self.hookTextLimit) characters from a hook. `hq role show \(role.name)` prints it whole.]"
        // Claude Code counts UTF-16 units; a margin stays under its cap.
        let room = Self.hookTextLimit - 100 - text.utf16.count - head.utf16.count
        guard role.text.utf16.count > room else { return text + head + role.text }
        var kept = "", used = 0
        for character in role.text {
            used += character.utf16.count
            if used > room - cut.utf16.count { break }
            kept.append(character)
        }
        return text + head + kept + cut
    }
}

/// Where a session goes (DESIGN.md §5): under `parent` (none: on the grid), right before `before`, else right after `after`,
/// else last among its sessions.
struct SessionPlace: Equatable {
    var parent: SessionItem.ID?
    var before: SessionItem.ID?
    var after: SessionItem.ID?

    init(parent: SessionItem.ID?, before: SessionItem.ID? = nil, after: SessionItem.ID? = nil) {
        self.parent = parent
        self.before = before
        self.after = after
    }

    /// A session's parent and order before a move, for its Undo.
    struct Kept {
        var parent: SessionItem.ID?
        var order: Double
    }
}

/// A session's moves by key, as a task's: ⇧↑ ⇧↓ ⇧→ ⇧←.
enum SessionMove {
    case up, down, left, right
}
