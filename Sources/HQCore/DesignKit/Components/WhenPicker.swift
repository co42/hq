import HQKit
import SwiftUI

/// The one place a time is picked (DESIGN.md §11): Later on a row, a reminder's time. Type a time ("tomorrow 9am",
/// "in 2h", "next friday at 3pm") or take a choice; ↑ ↓ move, Return picks. Pick Date & Time… shows a calendar.
struct WhenPicker: View {
    let now: Date
    let pick: (Date) -> Void
    @State private var text = ""
    @State private var index = 0
    @State private var calendar = false
    @State private var custom: Date
    @FocusState private var typing: Bool

    init(now: Date, current: Date? = nil, pick: @escaping (Date) -> Void) {
        self.now = now
        self.pick = pick
        _custom = State(initialValue: current ?? ReminderTime.date(.tomorrow, now: now))
    }

    private struct Choice: Identifiable {
        let id: String
        let title: String
        let detail: String
        let date: Date?
    }

    private var choices: [Choice] {
        var rows: [Choice] = []
        let typed = text.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty {
            let date = ReminderTime.parse(typed, now: now)
            rows.append(Choice(id: "typed", title: date.map(ReminderTime.full) ?? "Type a time: 16:00, tomorrow 9am, in 2h, fri",
                               detail: "", date: date))
        }
        rows += ReminderTime.Preset.available(now: now).map {
            let date = ReminderTime.date($0, now: now)
            return Choice(id: $0.rawValue, title: $0.title, detail: ReminderTime.brief(date, now: now), date: date)
        }
        return rows
    }

    var body: some View {
        let rows = choices
        VStack(alignment: .leading, spacing: Space.sm) {
            TextField("Tomorrow 9am, in 2h, fri…", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($typing)
                .onChange(of: text) { index = 0 }
                .onKeyPress(.downArrow) { index = min(index + 1, rows.count); return .handled }
                .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                .onSubmit { choose(rows) }
                .uiTestAnchor("when-field")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { position, choice in
                    Button { if let date = choice.date { pick(date) } } label: {
                        line(choice.title, detail: choice.detail, highlighted: position == index, dim: choice.date == nil)
                    }
                    .buttonStyle(.plain)
                    .disabled(choice.date == nil)
                    .onHover { if $0 { index = position } }
                    .uiTestAnchor("when:\(choice.id)")
                }
                Button { calendar.toggle() } label: {
                    line("Pick Date & Time…", detail: "", icon: .pickDate, highlighted: index == rows.count)
                }
                .buttonStyle(.plain)
                .onHover { if $0 { index = rows.count } }
                .uiTestAnchor("when-calendar")
            }
            if calendar {
                Divider()
                DatePicker("Day", selection: $custom, in: now..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                HStack(spacing: Space.sm) {
                    DatePicker("Time", selection: $custom, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.stepperField)
                        .labelsHidden()
                    Spacer(minLength: Space.sm)
                    Button("Set") { pick(custom) }
                        .mainButton()
                        .disabled(custom <= now)
                        .uiTestAnchor("when-set")
                }
            }
        }
        .padding(Space.md)
        .frame(width: Metric.pickerWidth)
        .onInWindow { typing = true }
    }

    /// Return: the highlighted choice, or the calendar.
    private func choose(_ rows: [Choice]) {
        if rows.indices.contains(index) {
            if let date = rows[index].date { pick(date) }
        } else {
            calendar.toggle()
        }
    }

    private func line(_ title: String, detail: String, icon: KitIcon? = nil, highlighted: Bool, dim: Bool = false) -> some View {
        HStack(spacing: Space.sm) {
            if let icon { icon.image.foregroundStyle(.secondary) }
            Text(title).kitType(.title).lineLimit(1).foregroundStyle(dim ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            Spacer(minLength: Space.sm)
            Text(numbers: detail, in: .secondary).foregroundStyle(.secondary)
        }
        .pickerLine(highlighted: highlighted)
    }
}

/// A button that opens the When picker under it: a form's (its time in words), a line's (brief, quiet) or a row's icon.
struct WhenButton: View {
    enum Style { case form, brief, briefIcon, icon }

    /// The time it shows and the picker starts on; none: tomorrow's.
    let date: Date?
    let now: Date
    var style = Style.form
    let help: String
    let anchor: String
    /// Whether the picker shows, when its view needs to know.
    var shown: Binding<Bool>?
    let pick: (Date) -> Void
    @State private var own = false

    private var picking: Bool {
        get { shown?.wrappedValue ?? own }
        nonmutating set { if let shown { shown.wrappedValue = newValue } else { own = newValue } }
    }

    var body: some View {
        button
            .help(help)
            .popover(isPresented: Binding(get: { picking }, set: { picking = $0 }), arrowEdge: .bottom) {
                WhenPicker(now: now, current: date) { picked in
                    picking = false
                    pick(picked)
                }
            }
            .uiTestAnchor(anchor)
    }

    @ViewBuilder
    private var button: some View {
        switch style {
        case .form:
            Button { picking = true } label: { Label { Text(numbers: ReminderTime.describe(date ?? now, now: now), in: .title) } icon: { KitIcon.later.image } }
                .pushButton()
                .fixedSize()
        case .brief, .briefIcon:
            Button { picking = true } label: {
                let brief = Text(numbers: ReminderTime.brief(date ?? now, now: now), in: .secondary)
                if style == .briefIcon { Label { brief } icon: { KitIcon.later.image }.labelStyle(.titleAndIcon) } else { brief }
            }
            .buttonStyle(.borderless)
            .kitType(.secondary)
            .foregroundStyle(.secondary)
            .fixedSize()
            .hoverPlate(.chip)
        case .icon:
            Button("When", icon: .later) { picking = true }
                .rowAction()
        }
    }
}
