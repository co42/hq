# HQ — architecture

How the code is laid out, what goes where, and the rules each layer keeps. Read it before you add a file, move code or reach outside the app. What HQ does: [PLAN.md](../PLAN.md). How it looks and acts: [DESIGN.md](../DESIGN.md). How it's checked: [TESTING.md](TESTING.md).

## The shape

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

One process, the app: the store, the vault index, the hook socket, the Ghostty bridge, the GitHub poller. The app binary is also the CLI: `~/.local/bin/hq` links into the bundle and talks to the running app over its socket (PLAN.md §7).

## Packages and targets

| Package · target | Is | Depends on |
|---|---|---|
| `HQKit` (its own package) · `HQKit` | the model's rules and parsing: tasks and their tree, statuses and flow, front matter, markdown grammar, faces, GitHub parsing and PR standing, hook events and the session state machine, the answer form's rules, the CLI's command specs and parser, partial edits, session places, pings and reminders, Claude Code's file formats, `TranscriptReader`. Foundation only, no disk, process or environment: `ThreadWork` (the instruction count perf checks judge) is the one exception | Foundation |
| `HQKit` · `HQFiles` | what HQ reads from the disk and the kernel: Claude Code's files and processes, a checkout's `.git`, a published page's title, `JSONFile`. Each reader hands its text to HQKit's parser | HQKit |
| `HQKit` · `HQKitTestSupport` | the GitHub fixture for HQKit's tests and the test copy; never in the user's HQ | HQKit |
| `HQCore` | the app as a library | HQKit, HQFiles |
| `HQTesting` | the self-test, UI test, snapshots, seed data, perf runs and galleries (`@testable import HQCore`) | HQCore, HQKitTestSupport |
| `HQ` | the user's app: `main` is `HQLaunch.run()`; no test code | HQCore |
| `HQDev` | the test copy: `TestHooks.install()`, then `HQLaunch.run()`; built with `-enable-testing` | HQCore, HQTesting |

Every app target has `.defaultIsolation(MainActor.self)`. `./build.sh` builds `HQ`, `./build.sh --dev` builds `HQDev`. HQKit's tests: `swift test --package-path HQKit`, a second, no app build.

## Folders

```
hq/
  CLAUDE.md  PLAN.md  DESIGN.md  ITERATION.md  README.md  RELEASE_NOTES.md
  docs/            ARCHITECTURE.md, TESTING.md, design/ (DESIGN.md's areas), DESIGN-HISTORY.md
  Package.swift  build.sh  Info.plist.in
  Sources/HQCore/  the app, a folder per concern (below)
  Sources/HQTesting/  its tests, by kind then area (below)
  Sources/HQ/  Sources/HQDev/   the two mains
  HQKit/           its package: HQKit/Sources/HQKit, HQKit/Sources/HQFiles, HQKit/Sources/HQKitTestSupport; HQKit/Tests with GitHub fixtures
  plugin/          .claude-plugin/plugin.json (no version: build.sh writes it), hooks/hooks.json, skills/, bin/hq
  .claude-plugin/marketplace.json
  Vendor/mermaid/  mermaid.js and its license, copied into the bundle by build.sh
  Vendor/phosphor/ the icons KitIcon names, compiled into DesignKit/PhosphorIcons.swift by tools/vendor-phosphor.sh
  Icon/            AppIcon.icon (Icon Composer), compiled into Resources/ by build.sh
  tools/           the gate, test runners, lints, perf and launch traces, the plugin installer (TESTING.md)
```

### Sources/HQCore

| Folder | Holds |
|---|---|
| `App/` | launch (`HQLaunch`, `AppDelegate`, `AppLifecycle`), the window, menus (`Commands`, `MenuState` and `MenuSnapshot`, `MenuTargets`, `MenuBarIcon`), `Settings`, `Prefs`, `Look`, `World`, `Shell`, `Setup`, logs and `HangWatch`, the pasteboard, keys |
| `Model/` | `AppModel` (what HQ shows and the selection), `Storage` and `Store`, `StoreImport` (v21's store, once), the session record (`Workspace.swift`), `Tracked`, `Memo`, `DiskIO` (the note writer's queue), Undo, `ModalRoute`, page selection, counts of who waits, dragging |
| `Sessions/` | hook events and session state, `SessionRuntime`, Ghostty and `TerminalAction`, start, close, restart, reopen, teams and moves, roles, answers, the start text (`StartContext`) |
| `Notes/` | the vault (`Vault`, `VaultSync`, `VaultWatcher`), tasks and their edits, files, artifacts' links, projects, the Archive, pings and reminders (`Notices`), banners, the Trash, the task edit log |
| `GitHub/` | the poller, the PR inbox and its groups, reviews, unread threads |
| `Slack/` | the token and the messages a link names |
| `Web/` | web views (`SignedInWebView`), Mermaid, find in page (its frames' script `find.js`, copied into the bundle) |
| `Agent/` | the CLI and the socket: `AgentCLI` (the binary's side), `AgentSocket`, `AgentCommands+<Area>` (what each command does), `AgentResult` and `AgentText` (what it prints) |
| `Views/<Area>/` | `Page` (`CockpitView`, the sections, toolbar parts), `Outline` (`TaskOutline`: a flat `NSTableView`, `OutlineCoordinator`, cells), `Sessions` (`SessionGrid`, an `NSCollectionView`, cards, the session window, the answer form, Roles, Closed Sessions), `Modal` (`ModalHost`, item windows, `Forms/`), `Markdown` (`MarkdownSurface`, viewer, editor, tables), `Settings`, `QuickOpen`, `Archive`, `Shared` (menus, rows, chips, drop zones) |
| `DesignKit/` | tokens (`Ink`, `Recipe`, `Metric`, `Motion`, `KitIcon`, `KitType`, `TypeFaces`, `LabelColor`), `Theme/`, one file per theme (`ThemeSpec`: `Slate.swift`, `Synthwave.swift`) naming every color and face, and `Components/`, the parts: cards, rows, chips, faces, glyphs, header controls, pickers, `HostedRoot`, `HoverPlate`, `CardsView`, `TextLine` and `KitField`, AppKit's text parts |
| `Probes/` | where test runs meet the app: `TestRun`'s flags, `LaunchHooks` (filled by `TestHooks.install()`), the UI test's anchors, `PerfCount`, the grid probes, `TestResults` |

### Sources/HQTesting

`Self/<Area>/` the self-test's sections, `UI/<Area>/` the UI test's groups, `Snapshot/` the snapshot pages, `Perf/` perf and stall checks, `Seed/` seed data and the GitHub and Slack fixtures, `Support/` the driver, `RecordedWorld`, `TestReset`, window capture, `Gallery/` the faces, animals, props and colors galleries. An area folder matches HQCore's where one exists.

## Layer rules

`tools/lint.pl code` holds each of these; a new rule goes there, not only here.

| Rule | Held by |
|---|---|
| `Model/`, `Sessions/`, `Notes/`, `GitHub/` and `Agent/` name no view type; the model's logic lives there or in HQKit, never in a view's file | "a view type in the model's folders" |
| A DesignKit part takes values: it names no `AppModel`, session, role, waiting item, `Store` or `Prefs` | "the model in DesignKit" |
| App code names no test code outside `Probes/`; test code joins through `LaunchHooks` | "test code in the app" |
| Views use DesignKit's tokens and parts only: no raw color, font size, animation or symbol name outside `DesignKit/` | "a raw color" and its three siblings |
| A color's value or a face's family is named only in its theme's file, `DesignKit/Theme/` (the faces' own art aside); Ink, Recipe, the sky and AppKit read `ThemeSpec.current` | "a color or a face named outside its theme" |
| A SwiftUI root in AppKit goes through `HostedRoot` | "a hosted SwiftUI root outside DesignKit" |
| A pop-up in a window is a `PopUp`, in the text color; a menu's Picker and a segmented switch are marked | "a pop-up in a window"
| AppKit text through DesignKit's text parts: a field or label is a `KitField`, a line is drawn by `TextLine.draw`, an attributed font is `TextLine.attributes` | "AppKit text outside DesignKit's text parts", "an AppKit font outside DesignKit's text parts" |
| Ghostty is called only from `World` and `TerminalAction`'s run; links, apps and files open through `world.open` and `world.reveal` | "a Ghostty call outside the world", "an app opened outside the world" |
| The pasteboard through `Pasteboard.board`; a permission prompt only from `Setup` | their lines |
| Markdown shows through `MarkdownSurface`, a form's through `MarkdownField` | "markdown outside MarkdownSurface" |
| A double-click through `SelectOpen`; a hover fill through `.hoverPlate()`; the pointing hand only on a text link; no cursor rects | their lines |
| A hook event's name is `HookEvent.Name`, never text | "a hook event's name as text" |
| No VoiceOver code (2026-12-04, Co) | "VoiceOver code" |
| `tools/lint.pl io`: no disk read, process wait or question to macOS on the main thread; HQFiles' readers are known | io |
| `tools/lint.pl perf`: nothing redraws every frame or draws through SwiftUI's GPU renderer; no formatter made per call | perf |
| `tools/lint.pl grid`: sizes on the 4 pt grid and the spacing scale; no `offset` or `position` | grid |

## The model by lifetime

`AppModel` holds what HQ shows and the user's selection. What lives on another clock is a part of its own:

- **`Settings`** (`model.settings`, `App/Settings.swift`): what the user sets and HQ remembers for them: the Backlog and Done toggles, folded sections and their order, the zoom, the PR filter and drafts, GitHub's lookback, Pinned Only, each task's fold and story filter, label colors, the projects' links, filter and Default's name, the tab Settings opens on. An `@Observable` class, saved whole as one Prefs value (`settings`, JSON) at each change; a field it can't read reads as its default. `AppModel.settingChanged` is the one place that follows a change. Settings › Appearance (`Look`) and HQ's bookkeeping (the highest task key, the reopen offer, the roles shipped, the vault's path, the login item) are Prefs keys of their own. Every preference is a typed `Prefs.Key`: its name, default and storage. v21's 17 separate keys are read once and kept for a return to v21; they go with the importer in v23.
- **`SessionRuntime`** (`model.runtime`, `Sessions/`): what HQ holds while sessions run and forgets at quit: the watches on their Claude's exit and transcript, Close and Restart's terminals by pid, background handles, each session's `TranscriptReader`, the hook events not yet in `sessions` (`activity`, `heldTools`), tabs waiting for a start, queued renames, the focus timer, the App Nap hold, the Claude Code installed. `ended(id)` drops a session's watches; `keep(only:)` drops all it holds for a session that left `sessions`, however it went.
- **`VaultSync`** (`model.vaultSync`, `Notes/`): the open vault's reading and writing: its scan cache and watcher, whether a scan runs or another follows, the notes it couldn't read or iCloud still holds, whether it was read, the notes HQ wrote or still writes. One per vault opened: a write queued for the last vault lands in that one's record, and a scan of it that ends after is dropped.
- **One transcript reader**: `TranscriptReader` (HQKit) reads a transcript on from where it stopped, whole lines once each, from its start when the file shrank or changed, into `TranscriptFacts` (titles, the last reply's model, effort and context, a later `/effort`, an interrupt, background tasks). It runs off the main thread on each prompt, Stop and write, and once per running session at launch. `AppModel.apply` merges the facts with what HQ set itself onto `SessionItem`, so a view reads one place.

## What follows the model

No list of what a view, menu or cache reads is kept by hand:

- **`Tracked`**: the menus and the counts (the toolbar, the sky, the menu bar's mark, the Dock's badge) are made under `withObservationTracking`, run again once a turn of the main loop after anything they read changed.
- **`MenuSnapshot`**: one `Equatable` value the menus read, set on `MenuState` only when it differs. When the keyboard moves between views, every menu is rebuilt at once; `keyboardMoved()` brings the one thing not observed (which window has the keyboard), and `flushMenu()` makes them now.
- **`Memo`**: a cache made from the model (the project lookup, label names, the notices the filter shows, the tasks' outputs), made under observation and dropped when something it read changes. Caches kept by a version (task tree and flow, session tree and grid, links) read `tasksVersion` and `sessionsStructure`, which are observed.
- **The outline** follows the same way (`OutlineCoordinator.follow`): what it read making its rows, the cells on screen and their heights, and what each cell the table made since read as it came into view (`Tracked.track`). SwiftUI gives it its width alone.

## Edits and Undo

The user's edit of a task, file, artifact, session, reminder or ping goes through one `AppModel.edit` (`changeTask`, `changeFile`, `changeArtifact`, `changeSession`, `changeNotice` for one item). HQKit's `ItemEdit` keeps, per item, the fields that differ (`Editable.editFields`; a place's parent and order together) and the old copy; its one Undo step puts back those fields on the items still there, so what a session, a hook or Obsidian changed since stays. Deletions, the Archive and roles keep their own Undo. A task's status changes only through `TaskItem.set(status:)`. Commands from the socket register no Undo.

## Storage

- **The store**: JSON files in `~/Library/Application Support/HQ/` (`Store.directory`; `APP_STORE` moves it): `sessions.json`, `artifacts.json`, `seen.json`, `reminders.json`, GitHub's last answer, Slack's messages. Each is HQFiles' `JSONFile`: read once at launch, written whole and atomically on a queue of its own a second after its last change, and at quit (`Storage.flush`). A file that doesn't read goes aside with a line in `store.log` and Setup's moved-aside problem; that part starts fresh. The app is the only writer: the CLI and hooks go through its socket. The Archive's index (`archive.json`) and the task edit log keep their own writers. `StoreImport` reads v21's SwiftData store once when there's no `sessions.json`; it goes in v23.
- **The vault**: tasks, files and roles are notes, the source of truth. Front matter is read and written line by line (`HQKit.FrontMatter`), only HQ's keys, so other keys keep their text. Every note write runs on one serial queue off the main thread (`DiskIO`), in order.
- **Prefs**: `Prefs.Key`s (above). A test copy's are its own, emptied at launch, kept beside its store.
- **Logs**: `~/Library/Logs/HQ/<name>.log` through `AppLog`, on one background queue, flushed at quit; a repeated line is counted once; a log past 1 MB keeps its newest half. What each log holds: PLAN.md §5, Logs.

## The outside world

What HQ reaches outside itself goes through one `World` (`App/World.swift`), chosen at launch: terminal actions, alerts, banners, Claude Code's records and processes, restart, `open` and `reveal`, the pasteboard, Slack's token and messages, where PRs come from, where the window opens, the login item, the plugin's installer, and whether HQ watches the user's Mac. A test copy's world (`RecordedWorld`, HQTesting) records what HQ would have done and never does it. `Store.isOverridden` means another store only, never "a test".

- **Ghostty**: AppleScript in-process (`NSAppleScript`), every script on one serial queue off the main thread, each Apple event given 3 s (a new tab 10 s): a busy Ghostty fails the call and never holds HQ. What a session does in its terminal is one `TerminalAction` (type, press, exit, close, focus, new tab) through `AppModel.perform`; clicks.log says what it came to.
- **Processes**: every process HQ waits for goes through `Shell.run`: its status, stdout and stderr, both pipes read at once. The hang sampler, the restart shell and the CLI opening HQ run on their own.

## Threads

The app's default isolation is the main actor. Disk reads, processes and parsing run off it: HQFiles' readers, `Shell.run`, the GitHub poll's decoding and comparing, the transcript reader, the vault scan, `JSONFile` writes. Their results land on the main actor a moment later. A value type crossing threads is `Sendable`; AppleScript and file reads are `nonisolated static` functions on such types.

## AppKit inside SwiftUI, Swift 6 at AppKit's edges

The fixes that held at these seams:

| Where | Do | Because |
|---|---|---|
| An AppKit view hosted in the page (the outline, the session grid) | its container is a `FillingView`, which sets its frame in `setFrameSize` and `layout`; never edge constraints | constraints stopped following the container: rows past an opened fold took no clicks |
| An AppKit view hosted only to measure or reach the window (`ClipWidth`, `WindowAccessor`, `.hqWindow()`) | its `hitTest` returns nil | a click on the page's empty space hit it, not the page |
| A SwiftUI view hosted in an AppKit view (`HostCell`, `BreathingView`, a task card's story and description, a session card, the open team's card) | through `HostedRoot`: its root set again only when the caller's key (every `Look` value it draws with, the content) or the zoom changed, counted, with its UI test anchors; the outline's updates past 12 in one turn wait for the next, logged | each set invalidates the window's constraints; AppKit throws once a layout passes more of those than the window has views |
| A table or collection inside SwiftUI's scroll view | its `enclosingScrollView` is nil; no scroll view of its own | it laid itself out to the page's scroll view and put cards past the edge |
| A control that acts on the press | AppKit takes the mouseDown and its release | a SwiftUI ancestor saw the mouseUp and unselected the row |
| A single click beside a double-click | `ClickTarget` or `SelectOpen`, never `onTapGesture(count: 2)` | SwiftUI holds the single click for the double-click interval |
| Rows during a drag | change nothing until the drag ends | a row change during a gap drag crashed in AppKit |
| Undo | one grouping per event, closed by AppKit | a manual `endUndoGrouping` crashed |
| KVO, notifications, timers, WebKit and `UNUserNotificationCenter` delegates, called on the main thread | a `nonisolated` method or closure, then `MainActor.assumeIsolated { … }` | the module's default isolation is the main actor |
| A completion called on a background queue (`NSItemProvider` loads) | never `assumeIsolated`; hop with `Task { @MainActor in … }` | `_dispatch_assert_queue_fail` |
| AppleScript, file reads off the main thread | `nonisolated static` functions on value types marked `Sendable` | |
| A method passed as a value (`.map(model.f)`) | a closure: `.map { model.f($0) }` | the method reference loses its isolation |
| An observer to remove | `isolated deinit` | |
| A cache under `@ObservationIgnored` | reads the observed values it depends on | a stale cache showed a deleted file |
| A note read empty while iCloud writes it | never trusted: read again | a subtask lost its parent |
| A note iCloud evicted (dataless: `SF_DATALESS`) | never read on the main thread, nor while evicted: the scan asks iCloud for all of them at once (`startDownloadingUbiquitousItem`) and reads each as it arrives | each read waited for its own download: launch took 6 minutes |
| `isFlipped` | `nonisolated` | read off the main thread as a drag draws |

## Where a change goes

| Change | Code | Doc |
|---|---|---|
| A rule of the model (tasks, sessions, PRs, the CLI's parsing) | HQKit, with its test | PLAN.md |
| Reading a file or process | HQFiles, its parser in HQKit | PLAN.md |
| What HQ does with the model | `Model/`, `Sessions/`, `Notes/`, `GitHub/`, `Slack/` | PLAN.md |
| A command | its spec in HQKit's `CommandSpec`, what it does in `Agent/AgentCommands+<Area>` | PLAN.md §7, the skills, `hq help` |
| How something looks or acts | `Views/<Area>/` on DesignKit's parts | its DESIGN.md area |
| A token or a part | `DesignKit/` | DESIGN.md §12, §16 |
| Something outside HQ (Ghostty, an app, a process, a banner) | a member of `World` and `RecordedWorld` | here |
| A check | `Sources/HQTesting/<kind>/<Area>/`, or HQKit's tests | TESTING.md |
