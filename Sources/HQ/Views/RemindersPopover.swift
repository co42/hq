import AppKit
import HQKit
import SwiftUI

/// The toolbar's Reminders (DESIGN.md §11, T-893): a field that adds one, then Due and Upcoming. No row is ever selected
/// (T-918): a double-click edits one in its place, a click anywhere else ends the edit; its actions float over its top
/// right under the pointer: Done, When, Edit, More.
struct RemindersPopover: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let due = model.dueReminders, later = model.upcomingReminders
        VStack(alignment: .leading, spacing: Space.sm) {
            ReminderAdder()
                .padding(.horizontal, Space.md)
            if due.isEmpty && later.isEmpty {
                Text("No reminders")
                    .kitType(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: Metric.boxRow)
                    .padding([.horizontal, .bottom], Space.md)
                    .uiTestAnchor("reminders-empty")
            } else {
                // Edge to edge, its margins inside: the scroll bar at the popover's right edge, as the page's (T-917).
                ScrollViewReader { scroller in
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            if !due.isEmpty { group("Due", due, urgent: model.urgentReminders) }
                            if !later.isEmpty { group("Upcoming", later, urgent: false) }
                        }
                        .padding(.top, Space.sm)
                        .padding([.horizontal, .bottom], Space.md)
                        .background { endsEdit }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: Metric.remindersHeight + Space.md)
                    .fixedSize(horizontal: false, vertical: true)
                    .onAppear { if let shown = model.reminderShown { scroller.scrollTo(shown) } }
                    .uiTestAnchor("reminders-scroll")
                }
            }
        }
        .padding(.top, Space.md)
        .frame(width: Metric.remindersWidth)
        .background { endsEdit }
        // Closed mid-edit, the edit row goes and saves.
        .onDisappear { model.reminderEditing = nil }
        .uiTestAnchor("reminders-popover")
    }

    /// A click on the popover's empty space ends an edit, as on a task's title.
    private var endsEdit: some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture { model.reminderEditing = nil }
    }

    private func group(_ title: String, _ rows: [Notice], urgent: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.sm) {
                Text(title.uppercased()).kitType(.groupLabel).foregroundStyle(urgent ? AnyShapeStyle(Ink.needsYouText) : AnyShapeStyle(.secondary))
                Text("\(rows.count)").kitType(.meta).foregroundStyle(.secondary)
            }
            .padding(.horizontal, Space.xs)
            ForEach(rows) { notice in
                Group {
                    if model.reminderEditing == notice.id {
                        ReminderEditRow(notice: notice)
                    } else {
                        ReminderRow(notice: notice)
                    }
                }
                .id(notice.id)
            }
        }
    }
}

/// "Remind me to…": Return adds it at its time (Tomorrow 9:00 unless picked), ⌘Return adds it important.
private struct ReminderAdder: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var due: Date?
    @State private var picking = false
    @FocusState private var typing: Bool

    var body: some View {
        let when = due ?? ReminderTime.date(.tomorrow, now: model.now)
        HStack(spacing: Space.sm) {
            KitIcon.new.image(Metric.iconRow).foregroundStyle(.secondary)
            TextField("Remind me to…", text: $text)
                .textFieldStyle(.plain)
                .kitType(.title)
                .focused($typing)
                .onSubmit { add(important: false) }
                .onKeyPress(.return, phases: .down) { press in
                    guard press.modifiers.contains(.command) else { return .ignored }
                    add(important: true)
                    return .handled
                }
                .uiTestAnchor("reminders-field")
            Button { picking = true } label: { Label(ReminderTime.brief(when, now: model.now), icon: .later).labelStyle(.titleAndIcon) }
                .buttonStyle(.borderless)
                .kitType(.meta)
                .foregroundStyle(.secondary)
                .fixedSize()
                .hoverPlate(.chip)
                .help("When it comes back")
                .popover(isPresented: $picking, arrowEdge: .bottom) {
                    WhenPicker(now: model.now, current: when) { date in
                        due = date
                        picking = false
                        typing = true
                    }
                }
                .uiTestAnchor("reminders-when")
        }
        .padding(.horizontal, Space.sm)
        .frame(height: Metric.boxRow)
        .background(Ink.chipFill, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .help("Return adds it, ⌘Return adds it important")
        .onAppear { typing = model.reminderShown == nil }
    }

    private func add(important: Bool) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.addReminder(text, at: due ?? ReminderTime.date(.tomorrow, now: model.now), important: important)
        text = ""
        due = nil
    }
}

/// One reminder: its tile, its words (two lines), what it links, when.
private struct ReminderRow: View {
    let notice: Notice
    @Environment(AppModel.self) private var model
    @State private var hovering = false
    @State private var picking = false

    var body: some View {
        let routes = notice.links.compactMap(ModalRoute.init(noticeKey:))
        HStack(alignment: .top, spacing: Space.sm) {
            KindTile(icon: .reminder, tint: notice.level == .important ? Ink.needsYou : Ink.draftTile)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    MarkdownLine.text(notice.text)
                        .kitType(.title)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(time)
                        .kitType(.meta)
                        .foregroundStyle(due && notice.level == .important ? AnyShapeStyle(Ink.needsYouText) : AnyShapeStyle(.secondary))
                        .fixedSize()
                }
                ReminderChips(routes: routes)
            }
        }
        .padding(Space.sm)
        .rowHighlight(selected: false, hovering: hovering)
        .overlay(alignment: .topTrailing) {
            if hovering { actions }
        }
        .contentShape(Rectangle())
        .onTapGesture { // lint: ok a click selects nothing and ends another row's edit, the second click edits
            if NSApp.currentEvent?.clickCount == 2 { edit() } else { model.reminderEditing = nil }
        }
        .onHover { hovering = $0 }
        .contextMenu { menu(routes) }
        .help(MarkdownLine.plain(notice.text))
        .uiTestAnchor("reminder:\(notice.id.uuidString)")
    }

    private var due: Bool { (notice.dueAt ?? .distantPast) <= model.now }

    private func edit() { model.reminderEditing = notice.id }

    /// "Tomorrow 9:00", or for one due "Today 9:00".
    private var time: String { ReminderTime.brief(notice.dueAt ?? notice.at, now: model.now) }

    private var actions: some View {
        HStack(spacing: 0) {
            Button("Done", icon: .markRead) { model.setDone(notice.id, true) }
                .frame(width: Metric.rowAction, height: Metric.rowAction)
                .hoverPlate(.chip)
                .help("Mark it done")
                .uiTestAnchor("reminder-done:\(notice.id.uuidString)")
            Button("When", icon: .later) { picking = true }
                .frame(width: Metric.rowAction, height: Metric.rowAction)
                .hoverPlate(.chip)
                .help("Change when it comes back")
                .popover(isPresented: $picking, arrowEdge: .bottom) {
                    WhenPicker(now: model.now, current: notice.dueAt) { date in
                        model.snooze(notice.id, until: date)
                        picking = false
                    }
                }
                .uiTestAnchor("reminder-when:\(notice.id.uuidString)")
            Button("Edit", icon: .edit, action: edit)
                .frame(width: Metric.rowAction, height: Metric.rowAction)
                .hoverPlate(.chip)
                .help("Edit it")
            Menu { menu(notice.links.compactMap(ModalRoute.init(noticeKey:))) } label: { Label("More", icon: .more) }
                .menuIndicator(.hidden)
                .fixedSize()
                .frame(width: Metric.rowAction, height: Metric.rowAction)
                .hoverPlate(.chip)
                .help("More")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.xs)
        .surface(radius: Radius.control, lifted: true, solid: true)
    }

    @ViewBuilder
    private func menu(_ routes: [ModalRoute]) -> some View {
        if let first = routes.first { Button("Open") { open(first) } }
        Button("Edit…", action: edit)
        Divider()
        Button("Done") { model.setDone(notice.id, true) }
        Menu("Later") {
            ForEach(ReminderTime.Preset.available(now: model.now), id: \.self) { preset in
                Button(preset.title) { model.snooze(notice.id, until: ReminderTime.date(preset, now: model.now)) }
            }
        }
        Divider()
        Button("Copy") { Pasteboard.copy(notice.text) }
        Divider()
        Button("Delete") { model.removeNotice(notice.id) }
    }

    private func open(_ route: ModalRoute) {
        model.remindersShown = false
        model.open(route)
    }
}

/// What a reminder links, under its words: two chips, then "+1", a menu of the rest. A click opens it and closes the popover.
private struct ReminderChips: View {
    let routes: [ModalRoute]
    @Environment(AppModel.self) private var model

    var body: some View {
        if !routes.isEmpty {
            HStack(spacing: Space.xs) {
                ForEach(routes.prefix(2), id: \.self) { route in
                    Button { open(route) } label: { OutputChip(route: route, plain: true, plated: true) }
                        .buttonStyle(.plain)
                        .help("Open \(model.title(of: route))")
                }
                if routes.count > 2 {
                    Menu("+\(routes.count - 2)") {
                        ForEach(routes.dropFirst(2), id: \.self) { route in Button(model.title(of: route)) { open(route) } }
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .kitType(.meta)
                }
            }
        }
    }

    private func open(_ route: ModalRoute) {
        model.remindersShown = false
        model.open(route)
    }
}

/// A reminder being changed in its row's place, laid out as the row: its words in a field, its time a button that picks
/// another (T-918). Return, or a click anywhere else, saves, as a task's title does; Escape cancels.
private struct ReminderEditRow: View {
    let notice: Notice
    @Environment(AppModel.self) private var model
    @State private var text: String
    @State private var due: Date?
    @State private var picking = false
    @State private var cancelled = false
    @FocusState private var typing: Bool

    init(notice: Notice) {
        self.notice = notice
        _text = State(initialValue: notice.text)
        _due = State(initialValue: notice.dueAt)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            KindTile(icon: .reminder, tint: notice.level == .important ? Ink.needsYou : Ink.draftTile)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    TextField("Remind me to…", text: $text)
                        .textFieldStyle(.plain)
                        .kitType(.title)
                        .focused($typing)
                        .onSubmit(finish)
                        .onKeyPress(.escape) { cancelled = true; finish(); return .handled }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .uiTestAnchor("reminder-edit-text")
                    Button { picking = true } label: { Text(ReminderTime.brief(due ?? notice.at, now: model.now)) }
                        .buttonStyle(.borderless)
                        .kitType(.meta)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .hoverPlate(.chip)
                        .help("Change when it comes back")
                        .popover(isPresented: $picking, arrowEdge: .bottom) {
                            WhenPicker(now: model.now, current: due) { date in
                                due = date
                                picking = false
                            }
                        }
                        .uiTestAnchor("reminder-edit-when")
                }
                ReminderChips(routes: notice.links.compactMap(ModalRoute.init(noticeKey:)))
            }
        }
        .padding(Space.sm)
        .background(Ink.chipFill, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .help("Return or a click elsewhere saves, Escape cancels")
        .onAppear { typing = true }
        // The field let go (another field took the keys): the edit ends, unless the When picker has them.
        .onChange(of: typing) { _, now in if !now && !picking { finish() } }
        .onChange(of: picking) { _, now in if !now { typing = true } }
        // However it ends (Return, a click elsewhere, the popover closing), it saves, unless Escape cancelled it.
        .onDisappear { if !cancelled { save() } }
    }

    private func finish() {
        if model.reminderEditing == notice.id { model.reminderEditing = nil }
    }

    private func save() {
        let what = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !what.isEmpty, what != notice.text || due != notice.dueAt else { return }
        model.editReminder(notice.id, text: what, due: due, level: notice.level)
    }
}

/// A reminder that links this row's item (T-311): an alarm before its title, orange once due when important, quiet while
/// it waits; a click shows it in the Reminders popover. The task rows draw the same in AppKit (`TaskCell`).
struct ReminderMark: View {
    let route: ModalRoute
    @Environment(AppModel.self) private var model

    var body: some View {
        if let notice = model.reminder(for: route) {
            let mark = model.reminderMark(notice)
            Button { model.showReminder(notice) } label: {
                KitIcon.reminder.image(Metric.iconRow)
                    .foregroundStyle(mark.due && notice.level == .important ? AnyShapeStyle(Ink.needsYou) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(PlateButtonStyle(shape: .chip, outset: CGSize(width: Metric.plateOutset, height: Metric.plateOutset)))
            .help(mark.help)
            .accessibilityLabel(mark.help)
            .uiTestAnchor("reminder-mark:\(route.selectionKey)")
        }
    }
}

