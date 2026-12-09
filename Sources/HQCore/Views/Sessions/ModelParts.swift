import HQKit
import SwiftUI

/// Model and Effort, two pop-ups with Claude Code's own first, by name ("Opus", "High"): Start a Session's and a role's
/// (T-446).
struct ModelPickers: View {
    let model: String?
    let effort: String?
    let anchor: String
    /// The two share the width their row gives them (Start a Session); else each is as wide as its value.
    var fills = false
    let set: (_ model: String?, _ effort: String?) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let own = app.claudeDefaults
        let ownModel = own.model.map(ClaudeModel.family)
        // A pick that is Claude Code's own shows as its first item.
        let shownModel = model.flatMap { ClaudeModel.family($0) == ownModel ? nil : $0 }
        let shownEffort = effort.flatMap { $0 == own.effort ? nil : $0 }
        HStack(spacing: Space.sm) {
            PopUp("Model", selection: Binding(get: { shownModel ?? "" }, set: { set($0.isEmpty ? nil : $0, effort) }), fills: fills) {
                Text(ownModel ?? "Default Model").tag("")
                Divider()
                ForEach(models(but: ownModel), id: \.self) { Text(ClaudeModel.family($0)).tag($0) }
            }
            .labelsHidden()
            .fixedSize(horizontal: !fills, vertical: false)
            .help("The model it starts on; the first: Claude Code’s own")
            .uiTestAnchor("\(anchor)-model")
            .background(Self.shows("\(anchor)-model", shownModel.map(ClaudeModel.family) ?? ownModel ?? "Default"))
            PopUp("Effort", selection: Binding(get: { shownEffort ?? "" }, set: { set(model, $0.isEmpty ? nil : $0) }), fills: fills) {
                Text(own.effort.map(ClaudeModel.effortTitle) ?? "Default Effort").tag("")
                Divider()
                ForEach(ClaudeModel.efforts.filter { $0 != own.effort }, id: \.self) { Text(ClaudeModel.effortTitle($0)).tag($0) }
            }
            .labelsHidden()
            .fixedSize(horizontal: !fills, vertical: false)
            .help("How hard it thinks; the first: Claude Code’s own")
            .uiTestAnchor("\(anchor)-effort")
            .background(Self.shows("\(anchor)-effort", shownEffort.map(ClaudeModel.effortTitle) ?? own.effort.map(ClaudeModel.effortTitle) ?? "Default"))
        }
    }

    /// The aliases, and a full name a role or a session already has, without Claude Code's own.
    private func models(but own: String?) -> [String] {
        (ClaudeModel.aliases + (model.map { ClaudeModel.aliases.contains($0) ? [] : [$0] } ?? [])).filter { ClaudeModel.family($0) != own }
    }

    /// What a pop-up shows, as an anchor of its own for the UI checks.
    private static func shows(_ anchor: String, _ value: String) -> some View {
        Color.clear.uiTestAnchor("\(anchor)=\(value)").id(value)
    }
}

extension SessionItem {
    /// "Opus VH · 442k" on a card: its model's family, its effort short, its context in k; nil while its model is unknown, never the effort alone (T-930).
    var modelLine: String? {
        guard let model else { return nil }
        let run = [ClaudeModel.family(model), effort.map(ClaudeModel.shortEffort)].compactMap(\.self).joined(separator: " ")
        return [run, contextTokens.map(ClaudeModel.shortTokens)].compactMap(\.self).joined(separator: " · ")
    }

    /// The same in full, for its tooltip: "claude-opus-5-5, effort Very High, 441,898 tokens in its context".
    var modelHelp: String? {
        guard let model else { return nil }
        return [model, effort.map { "effort \(ClaudeModel.effortTitle($0))" },
                contextTokens.map { "\($0.formatted()) tokens in its context" }].compactMap(\.self).joined(separator: ", ")
    }
}

/// Model ▸, Effort ▸ and Role ▸ for a running session, the current one checked: they type /model, /effort or its new role in its terminal while
/// it waits for its next message (T-446).
struct RunMenus: View {
    let session: SessionItem
    @Environment(AppModel.self) private var model

    var body: some View {
        let ready = model.canChangeRun(session)
        Picker("Model", selection: Binding(get: { session.model.map { ClaudeModel.family($0).lowercased() } ?? "" }, // lint: ok menu
                                          set: { model.changeRun(session.id, model: $0) })) {
            ForEach(ClaudeModel.aliases, id: \.self) { Text(ClaudeModel.family($0)).tag($0) }
        }
        .disabled(!ready)
        Picker("Effort", selection: Binding(get: { session.effort ?? "" }, set: { model.changeRun(session.id, effort: $0) })) { // lint: ok menu
            ForEach(ClaudeModel.efforts, id: \.self) { Text(ClaudeModel.effortTitle($0)).tag($0) }
        }
        .disabled(!ready)
        // Its role, told to it in its terminal (T-666).
        Picker("Role", selection: Binding(get: { model.role(named: session.role)?.name ?? "" }, // lint: ok menu
                                         set: { model.changeRole(session.id, to: $0.isEmpty ? nil : $0) })) {
            Text("None").tag("")
            Divider()
            ForEach(model.roles, id: \.name) { Text($0.name).tag($0.name) }
        }
        .disabled(!ready)
    }
}
