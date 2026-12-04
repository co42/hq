import Foundation
import HQKit

extension AgentCommands {
    static let roles: [AgentCommand] = [
        AgentCommand(name: "role show", summary: "Show a role: its color, its line, the text a session with it starts with, and the open sessions that have it.",
                     params: [.init(name: "role", required: true, positional: true, help: "its name, as hq ls roles lists it")],
                     example: "hq role show Leader", output: roleOutput + "; body and text, the role's text as role edit --body takes it; printed, what hq prints", readOnly: true) { args, model in try roleShowCommand(args, model) },
        AgentCommand(name: "role new", summary: "Make a role: a note in HQ's roles, its text what a session started with it gets, at start, on resume and after a compact.",
                     params: [.init(name: "name", required: true, positional: true, help: "its name, short: Reviewer"),
                              .init(name: "line", help: "one line: what a session with it does"),
                              .init(name: "color", help: "its chip's color: mint, teal, cyan, blue, indigo, purple, pink, brown or gray (default: from its name)"),
                              .init(name: "model", help: "the model its sessions start on: opus, sonnet, haiku, fable or a full name (default: Claude Code's own)"),
                              .init(name: "effort", help: "their effort: low, medium, high, xhigh or max (default: Claude Code's own)"),
                              .init(name: "body", help: "its text in markdown; - reads stdin")],
                     example: "hq role new Reviewer --line \"Reviews one pull request, never pushes.\" --color pink --body -", output: roleOutput + "; text") { args, model in
            try roleNewCommand(args, model)
        },
        AgentCommand(name: "role edit", summary: "Change a role's name, line, color, model, effort or text. Its sessions get a new text when they next start, resume or compact; a new name follows to them.",
                     params: [.init(name: "role", required: true, positional: true, help: "its name"),
                              .init(name: "name", help: "a new name: the note is renamed"),
                              .init(name: "line", help: "the new line"),
                              .init(name: "color", help: "the new color"),
                              .init(name: "model", help: "the model its sessions start on; none: Claude Code's own"),
                              .init(name: "effort", help: "their effort: low, medium, high, xhigh or max; none: Claude Code's own"),
                              .init(name: "body", help: "the new text in markdown; - reads stdin")],
                     example: "hq role edit Reviewer --line \"Reviews one PR\"", output: roleOutput + "; text") { args, model in try roleEditCommand(args, model) },
        AgentCommand(name: "role delete", summary: "Delete a role: its note goes to the Trash. Sessions that have it keep the text they started with.",
                     params: [.init(name: "role", required: true, positional: true, help: "its name")],
                     example: "hq role delete Reviewer --yes", output: "{deleted: name}, or without --yes {wouldDelete: name}", destructive: true) { args, model in
            try roleDeleteCommand(args, model)
        },
    ]
}
