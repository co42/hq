# HQ

A native macOS cockpit for a day of work with [Claude Code](https://claude.com/claude-code). One page shows your Claude sessions and what they're doing, the pull requests that wait on you, the files and artifacts your sessions wrote, and your tasks as one outline, their backlog behind a toggle. Anything bigger opens in a sheet over it.

HQ indexes and links; other apps do the work. Ghostty runs the sessions, an Obsidian vault holds tasks and notes as plain markdown, GitHub holds pull requests, claude.ai hosts artifacts. HQ never owns a terminal and never locks your data in: delete it and your notes are still notes.

> HQ is a personal tool, built for one workflow (Ghostty, Obsidian, `gh`, macOS 27) and used every day. It's shared as it is: expect to adapt it to yours. What changed in each release: [RELEASE_NOTES.md](RELEASE_NOTES.md).

## The page

| Section | What it shows |
|---|---|
| **Sessions** | A card per Claude Code session, with a generated face (one of 50 animal heads, some in a hat or glasses; people instead in Settings › Appearance) and its live state: working, asks a question, plan ready, wants permission, done, failed. Its question, plan or permission is answered in its window (a click on its state, "Asks · 11m", opens it there) as well as in its terminal, whichever comes first. Opening one focuses its Ghostty terminal; an ended one resumes in a new tab. A session another one started sits in that one's team, inside its card: their faces with their state, and a toggle that opens the card to a row per session. Cards and a team's rows drag as tasks do: between them a line shows where one lands; dropped on another session, a menu asks to move it under, above or below it; ⇧ with the arrows moves the selected one. New Session… takes a role, a parent session (the new one opens in its Ghostty window) and a history to start from (another session's conversation so far); the masks on the section's header open Roles, where each role's line and text are edited; a running session's menu changes its role (Role ▸), and tells it in its terminal |
| **Pull Requests** | One inbox, grouped by what you do next: *Replies* (a mention or a reply on a PR or an issue outside the others, until you read it), *Review* (waiting for your review), *Fix* (yours with changes requested or failed checks), *Merge* (yours, approved, while their checks run too), *Waiting for review* (yours that no one reviewed yet), and at the card's foot "2 drafts · Show", "4 waiting on others · Show" (the reviews you gave) and "2 dismissed · Show" (what you dismissed, until it changes). A stack of PRs is its base's row, its icon counting the PRs stacked on it: click the icon (or →) to open the stack in place, the icon turning dark gray, again (or ←) to fold it; a PR in it that needs you also shows on its own in its group, "on #80". Each row its state as a colored pill, a speech bubble counting what people wrote since you last looked (opening the PR, answering it or reading it on github.com clears it), and its checks as one glyph, a ring turning while they run; hover a failed one for each failing check's workflow and job; then its date, "2d", when your review was asked or it was updated (hover for the full date), in the same column as the files' and artifacts' dates; in a window under 900 pt the date and the task key end the byline instead, giving the title the room. Waiting on others stays folded by default (what needs you: Review, Fix and Merge, every review waiting for you even when someone else approved it, minus the ones you dismissed until they change; then yours waiting for review; `hq ls prs` lists the same, each PR once, `--all` Waiting on others and Dismissed too); its Show, or View › Pull Requests › All, shows it. HQ looks for changes on GitHub every 30 seconds while its window is on screen and shows them within about half a minute, asks for everything every two minutes, and again as you leave a PR's page. A PR's or an artifact's page, and a note, searches like a browser: ⌘F, ⌘G, Escape |
| **Tasks** | One outline, edited like a markdown todo list. At rest it shows what's open now, todo and doing; its Backlog and Done toggles show backlog and done tasks where they sit, and ⇧⌘B moves a task to the backlog or out of it. ⌃⌘A sends a story to the Archive, Task › Archive All Done… every story done throughout, out of what HQ reads at launch; the Archive (⇧⌘A) finds a story by any task under it and brings it back. Return adds a task, Tab nests it, a drag moves it. Each task is a card with its session's face first, its key and its links (a PR with one glyph for where it stands: its checks while they run or failed, else its review, waiting, approved or changes requested; hover it for both); each top-level task with subtasks is a story, its card one line with its title first and its progress under it while folded, and says how many days it has been in its status ("3d"); a task with subtasks is a block, its subtasks indented, and its chevron shows or hides them; a story's filter button shows only its Blocked and doing tasks. A task's window shows its subtasks the same way. A task can be Blocked (with a reason or not), blocked by another task (a chip on its card, a click shows that task) or come after one (its window lists them): B, ⇧B, A. A button in a card's corner shows its description; Space opens the task. ⌘-click, ⇧-click and X select several tasks, to move, mark, drag or delete them together. Dropped on another task, a task asks where it goes or how it links; dragged out it types its line in Ghostty ("Task T-12: Title", as Copy and ⌘C give for any item). Each task is a note in the vault, linked to its sessions, PRs, files, artifacts and Slack messages. New Task… (⌘N) adds one from a small sheet, with the Slack link you just copied |
| **Files and Artifacts** | The notes your sessions wrote in the vault, and the claude.ai pages they published, shown live in the app. Those whose tasks are all archived fold into each card's foot, "22 archived · Show". A note or a description edits in place, looking as it reads: a double-click puts the caret where you clicked, lists continue on Return, ⌘B, ⌘I and ⌘K mark words, checkboxes tick on a click; a table or a diagram expands to the whole sheet, where a table sorts and copies its rows and a diagram zooms |

Attention is earned: only what needs you is orange (a session that asks, a ping, a due reminder), and the page shows state; the one "new" is what people wrote on a PR. Who waits shows by face in the toolbar, after Reminders, wherever the page is scrolled: a click on a face brings that session's terminal forward. Due reminders count on the Reminders button instead, and HQ's mark in the menu bar counts both. A session that pings you (`hq ping`: work ready to check) says Pinged on its card, its face badged wherever it shows, until you look at its terminal or answer it; its banner shows its name and face. **Reminders**, yours or a session's, are in the toolbar's Reminders, after + and Projects (⌘J): a popover with what's due and what comes later, a field to add one, Done, When and Edit on each; due ones are counted on the button, orange, each with a banner whose Done and In 1 Hour act from there. Remind Me… on a task, a PR, a file or an artifact sets one about it, and marks its row; a PR then waits under Dismissed until it comes due. ⌘K opens Quick Open: a top hit, then three of each kind, closed sessions too, ready to resume. The toolbar's Projects button hides a few projects, or shows only one (Only, on a project's line), everywhere at once: their sessions, tasks, PRs, files, reminders and banners; what doesn't belong to a project is in Default. While one project shows alone, the tasks, reminders, files and sessions you create start in it. Settings › Projects gives a project its folders and GitHub repositories, which place sessions and PRs in it, renames it (a name in use merges) or deletes it. While you scroll through a section, its header and its buttons stay at the top of the page until the next section's header takes their place.

The look is native macOS 27: raised cards that catch the light on a calm canvas, a soft sky at the top and foot of the window that follows the day, cards that light up while they need you or work, and Liquid Glass for everything that floats (the toolbar, the section bar, the modal's header). The section bar counts in orange what waits on you in each section: Sessions that ask, failed or pinged you, pull requests to review, fix or merge. Settings › Appearance tunes each light, and sets the order of the page's sections: drag one onto another. [DESIGN.md](DESIGN.md) has every rule.

## How it works

```
 Ghostty ◄──── AppleScript: focus, new tab, input ───────┐
                                                          │
 Claude Code + hq plugin                                  │
   hooks ─── hq hook ──┐                                  │
   skills ── hq …  ────┤ Unix socket                      │
                       ▼                                  │
             ┌───────────────── HQ.app ───────────────────┴─┐
             │ sessions: hook events (memory) + store       │
             │ store: sessions, artifacts, reminders        │◄── GraphQL ── api.github.com
             │ vault index: tasks, files (memory)           │◄── FSEvents ── <vault>/hq/
             └──────────────────────────────────────────────┘
```

- **One process**, the app: a store for what has no file (sessions, artifacts, pings and reminders), an index of the vault, the hook socket, the Ghostty bridge and the GitHub poller. It stays alive when its window closes. With a Slack token, it reads a linked Slack message once to name it, and never writes to Slack.
- **The `hq` command** is the app's own binary, linked at `~/.local/bin/hq`. It talks to the running app over a Unix socket.
- **A Claude Code plugin** (`plugin/`): its hooks report every session event through `hq hook`, which always exits 0, fast, and never opens the app. Its two skills (`hq`, `hq-files`) teach Claude to keep tasks current (`doing` when it starts, a description kept up to date, a ping when you must check something) and to write plans and reports as notes linked to their task.
- **Tasks and files are notes** under `<vault>/hq/tasks/` and `<vault>/hq/files/`. HQ writes only the front matter keys it owns, line by line, so everything else in a note keeps its exact text:

```yaml
---
title: Retry budget for blob uploads
status: doing           # backlog | todo | doing | done
project: Registry
tags: [perf]
parent: T-9             # subtasks are their own notes
links: [https://github.com/acme/registry/pull/418]
sessions: [2f1c9e0a-…]
---
The description, in markdown.
```

## Requirements

- macOS 27, with the Swift 6.4 toolchain (Xcode 27 or its command line tools)
- [Claude Code](https://claude.com/claude-code)
- [Ghostty](https://ghostty.org), which HQ drives through AppleScript (macOS asks for Automation access once)
- A folder of markdown notes: Obsidian's iCloud vault named "Notes" by default, any other in Setup
- The [GitHub CLI](https://cli.github.com), signed in with `gh auth login`, for the pull requests
- `jq`
- Optional: a Slack user token (Settings › Slack, the scopes it needs listed there), for Slack links named by their message

## Install

```sh
git clone https://github.com/co42/hq.git
cd hq
./build.sh --force "install"   # builds, signs, installs /Applications/HQ.app, links ~/.local/bin/hq
tools/install-plugin.sh        # or Setup › Install in the app
```

Then open HQ. Its Setup sheet checks the three things it needs (the plugin, Ghostty access, the vault) and fixes each with a button. Claude Code sessions started after the plugin is installed show up on their own.

- `--force "install"`: `build.sh` installs on its own only a tree `tools/check.sh --release` passed on this Mac; a fresh clone hasn't run it.
- The version (About HQ, `hq --version`) is `RELEASE_NOTES.md`'s top entry: `16.1` for a release (the entry dated, the tree committed), `17-unreleased` for another install, `17-dev` for the test copy.
- `build.sh` signs with your Apple Development certificate when it finds one, ad hoc otherwise; `SIGN_IDENTITY` picks another.
- The plugin installer adds a local marketplace, installs `hq@hq` for every session, and allows `Bash(hq:*)` in `~/.claude/settings.json`. Undo: `claude plugin uninstall hq@hq && claude plugin marketplace remove hq`.

## The `hq` command

Mostly for Claude, through the plugin's skills, but it works from any terminal:

```sh
hq ctx                                    # this session's role and leader, what it works on, the sessions it started
hq ls tasks | sessions | prs | files | artifacts | projects | reminders | roles
hq ls sessions --here                     # the sessions in this repository
hq ls sessions --tree                     # each team under its top session
hq ls files --search "retry budget"       # notes with every word in the title, project or #tags; artifacts too
hq task add "Dedup layers on push" --project Registry -q    # prints the new key
hq task move T-12 doing                   # backlog | todo | doing | done
hq task move T-12 --after T-34            # its place in the list (--before, --first, --last)
hq task show T-12 --deep                  # with each open subtask's description
hq task tick T-12 "At most 3 attempts"    # one checklist item
hq task edit T-12 --section Status --body -   # one section of the description
hq task link T-12 <PR URL | T-34 | note name | artifact URL | session id>
hq ping "PR #418 is ready to merge: the canary is green" --task T-12
hq remind "Look at the canary again" --at "tomorrow 9:00"
hq file new "Retry budget plan" --task T-12 --body -
hq session new "T-12 Retry budget" --task T-12 --role Worker   # from a session: under it, in its Ghostty window
hq session new "T-12 Retry budget" --task T-12 --beside        # a handoff: at this session's level
hq session close 41ccc6                   # a session you started, its task done; hq session resume 41ccc6 brings it back
hq session clear 41ccc6                   # /clear at its prompt before other work: a fresh conversation on the same card, its new id printed
hq session edit 41ccc6 --name "T-14 Dedup layers"   # renamed for its next task: /rename typed at its prompt
hq session link https://github.com/acme/registry/pull/418   # this session on a PR's row; unlink takes it off; session new --pr starts one linked
hq role show Leader                       # a role's line and text; role new | edit | delete
```

Roles are notes in `<vault>/hq/roles/`: a color, one line, and the text a session started with the role gets, at its start, on resume and after a compact. Leader and Worker ship with HQ.

`hq help <command>` gives a command's options, an example and the shape of its `--json`. A list cut at its page says so on its last line.

## Development

```
HQKit/          its own package, the model, no UI: task tree, statuses, front matter, GitHub parsing, hook events
Sources/HQCore  the app, a folder per concern (docs/ARCHITECTURE.md): App, Model, Sessions, Notes, GitHub,
                Slack, Web, Agent, Views/<Area>, DesignKit (tokens and parts), Probes
Sources/HQTesting  its tests: the self-test, the UI test, snapshots, seed data, perf runs, galleries
Sources/HQ, HQDev  the two apps' mains: your HQ, with no test code, and the test copy
plugin/         the Claude Code plugin: hooks and skills
tools/          snapshots, tests and lints
```

`./build.sh --dev [--debug]` installs a test copy at `~/Library/Developer/HQ/HQ.app`, which the tools run. Every check runs beside your own HQ, on a throwaway store and vault in `/tmp`, with its window kept behind yours:

| Check | Command |
|---|---|
| **Every check below, in one run, with a summary** (the gate) | `tools/check.sh` (`--fast`: a debug build; `--release`: the perf budgets too) |
| Unit tests | `swift test --package-path HQKit` |
| Model self-test | `tools/selftest.sh` |
| UI test: real clicks and keys | `tools/uitest.sh` |
| Snapshots of every screen, light and dark, at two widths | `tools/snap.sh` (to `/tmp/HQ-shots/`) |
| The code rules: DesignKit tokens and parts, the 4 pt grid, nothing redrawn every frame, no disk read or wait on the main thread | `tools/lint.pl` (one of them: `tools/lint.pl grid`) |
| The 4 pt grid on screen | `tools/shots.sh layout /tmp/HQ-shots/*-layout.json` |
| The docs, skills, `hq help` and the hook's start text against the CLI | `tools/docs-lint.sh` |
| What sessions typed that `hq` refused, since a date | `tools/hq-usage.sh --since 2026-11-10` |

Views use DesignKit's tokens and parts only: no raw colors, fonts, radii, durations or symbol names outside `Sources/HQCore/DesignKit/`. The plugin has the app's version, written into the bundled copy by `build.sh`, which installs it when it differs from the installed one, or reinstalls it when its files changed at the same version: a change under `plugin/` reaches sessions started after an install.

The docs: [PLAN.md](PLAN.md) for what HQ does (model, decisions, CLI), [DESIGN.md](DESIGN.md) for how it looks and acts (an index, an area file each), [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for how the code is laid out, [docs/TESTING.md](docs/TESTING.md) for every check and its variables. [CLAUDE.md](CLAUDE.md) holds the rules for Claude sessions that work on HQ and says which doc to read for which change.

## License

[MIT](LICENSE). HQ started from [bama](https://github.com/daveebbelaar/bama)'s macOS app and agent-cli templates (MIT), and bundles [Mermaid](https://github.com/mermaid-js/mermaid) (MIT) to draw diagrams in notes and [Phosphor Icons](https://phosphoricons.com) (MIT) for its icons, and Synthwave's faces, [Geist](https://github.com/vercel/geist-font) and [JetBrains Mono](https://github.com/JetBrains/JetBrainsMono) (SIL Open Font License 1.1): their notices are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
