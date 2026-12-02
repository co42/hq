# hq — plan

hq is the user's cockpit for a day of work with Claude Code: a native macOS app docked on the right half of the screen, with Ghostty on the left. One page shows their Claude sessions with their faces and live state, the pull requests that wait on them, and their tasks as one outline, the backlog a status in it; anything bigger opens in a sheet over it. hq indexes and links; other apps do the work: Ghostty runs sessions, Obsidian holds the notes, the browser shows artifacts, GitHub holds PRs and issues.

How it looks and behaves: [DESIGN.md](DESIGN.md). The build plan this was rebuilt from: the HQ file "2026-11-04 - HQ cockpit build plan" (T-46).

Legend: ✅ verified on this Mac or in source · 🔍 to check during the build.

## 1. Principles

- **Tailored to the user.** Built from their workflow (Ghostty, Obsidian, worktrees, GitHub), not from another tool. Never look at, copy or model anything on claude-run: not its code, UI, data model, words or skills.
- **One page.** The cockpit is the only view; everything else is a sheet over it. No folders, sidebar, view picker, inspector or comments (2026-11-04).
- **hq never owns a terminal.** The user arranges Ghostty as they like. hq finds a session's terminal and focuses it, or opens a tab to start or resume one.
- **Files are the truth where they exist.** Tasks and files are Obsidian notes; hq writes only the front matter keys it owns. hq's store holds only what has no file: sessions, artifacts, pings and reminders, what the user acknowledged.
- **Hooks never slow Claude.** Fast, always exit 0; the next event repairs a missed one.

## 2. Decisions

| Topic | Decision |
|---|---|
| App | SwiftUI on macOS 27 only (2026-11-05), AppKit where SwiftUI falls short (the outline, the session grid, the Ghostty bridge, text editors). Swift 6.4, a Swift package, no Xcode project |
| Names | App `HQ`, bundle id `io.github.co42.hq`, CLI `hq` |
| Process | One process, the app: store, vault index, hook socket, Ghostty bridge, GitHub poller. Stays alive when its window closes |
| CLI | The app binary is the CLI (bama `agent-cli`): `~/.local/bin/hq` links into the bundle and talks to the running app over a Unix socket. If the app is closed, `hq` opens it in the background; `hq hook` never does: it keeps the event in `pending-hooks.jsonl` (compact, 4 MB cap), which the app replays at launch with the events' own times |
| Store | SwiftData in `~/Library/Application Support/HQ/`: sessions, artifacts and seen records. Beside it as JSON: GitHub's last answer, and `reminders.json` (pings and reminders, when the user last looked at who waits, review banner keys). Live session state stays in memory |
| Vault | `~/Library/Mobile Documents/iCloud~md~obsidian/Documents/Notes`; hq's folder is `hq/` with `tasks/` and `files/`. Front matter read and written line by line (`HQKit.FrontMatter`), so other keys keep their text |
| Claude plugin | `plugin/` in this repo, installed globally through a local marketplace: hooks and skills. `Bash(hq:*)` allowed in `~/.claude/settings.json` |
| Ghostty | AppleScript in-process (`NSAppleScript`), every script on one serial queue off the main thread, each Apple event given 3 s (a new tab 10 s): a busy or hung Ghostty fails the call and never holds HQ. Automation permission |
| GitHub | GraphQL with the token from `gh auth token`, a few aliased queries per poll sent together, read-only |
| Artifacts | claude.ai links captured from hooks, shown live in a web view with HQ's own claude.ai sign-in |
| Signing | Apple Development certificate, installed to `/Applications/HQ.app` |
| Waits and reminders | No list of events (2026-12-01, T-893): what waits on the user shows on what it's about, a session's wait and ping on its card and face, what people wrote on a PR on its row, reminders in the toolbar's Reminders; the page shows state. macOS banners, the Dock badge and HQ's mark in the menu bar for who waits (2026-11-06); the mark adds the reminders due to its count (2026-12-02, T-919) |
| Look | Native chrome (toolbar, sheets, menus); raised cards on a canvas under a sky that follows the day; Liquid Glass for everything that floats (toolbar, section bar, section controls, hover controls, the modal's header); the Mac's accent and system colors for meaning. All of it in DESIGN.md |

## 3. Verified facts

| Topic | Finding |
|---|---|
| Machine ✅ | `actool` needs `sudo xcodebuild -runFirstLaunch` once. Design widths: half of a 3008×1692 pt display (1504 pt) and half of a 1512×982 pt laptop screen (756 pt). An Apple Development certificate needs the WWDR G3 intermediate, and `security set-key-partition-list -S apple-tool:,apple:,codesign: -s` so `codesign` stops asking for the login password on every build. With Screen Recording for the terminal, snapshots are real window captures |
| Ghostty ✅ | 1.4.0, dictionary in `/Applications/Ghostty.app/Contents/Resources/Ghostty.sdef`. Terminals have a stable `id`, `name`, `working directory`, `pid`, `tty` and a writable `name override`. Commands: `new window`, `new tab`, `split`, `focus` (brings the window front, selects tab and split), `input text` (pasted), `send key`, `close`. Surface configuration: `command`, `initial working directory`, `initial input`, `environment variables`, `wait after command`. No screen contents, no window frame. Automation prompt on first use |
| Hooks ✅ (S4, Claude Code 2.1.317) | Command hooks get the event JSON on stdin; SessionStart stdout reaches the model as context. Common fields: `session_id`, `transcript_path`, `cwd`, `hook_event_name`. `/clear` = SessionEnd(`clear`) then SessionStart(`clear`) with a new `session_id`. AskUserQuestion and ExitPlanMode also raise PermissionRequest and a `permission_prompt` Notification. Nothing fires on Esc, rejection or interrupt. `idle_prompt` 60 s after activity. Stop carries `last_assistant_message`; PermissionRequest carries `tool_name` and `tool_input`; PreToolUse ExitPlanMode carries `planFilePath`. An event fired inside a subagent or teammate carries `agent_id` and `agent_type` (hooks reference, 2026-11-11). Plugin `bin/` is last on the Bash PATH and absent from the hook PATH. A skill with `allowed-tools` needs approval to load: don't use it |
| Claude CLI ✅ | `--resume <id>` works from any cwd; `--session-id`, `-n/--name`, `--fork-session`, `--permission-mode` |
| Transcripts ✅ | `~/.claude/projects/<cwd with non-alphanumerics → '-'>/<session_id>.jsonl`, with `custom-title` and `ai-title` entries. The format is internal: best effort |
| Vault ✅ | Bases and the tag pane are on. Claude-written notes already live in `work/claude/` as `YYYY-MM-DD - Title.md` with front matter `title, date, tags, status`, Mermaid in the body. hq follows that convention |
| bama ✅ | Template: Swift package (app, Kit, tests), `build.sh` → signed `.app`, snapshot mode (PNG per page, light and dark), `--selftest`, `Space` 4 pt grid with a lint and layout probes. `agent-cli` adds the socket CLI linked to `~/.local/bin` |
| Artifact tool ✅ | Named `Artifact`; its PostToolUse response holds the page's `https://claude.ai/artifact/<id>` URL |
| Test runs ✅ | Beside a running HQ, SwiftUI doesn't open a second copy's `Window` at launch: test runs open it through Window › HQ, with `-ApplePersistenceIgnoreState YES`. macOS hands synthetic clicks to an `NSTableView` only in the active app, so a background UI test reports those checks as SKIP. An inactive app has no key window, so AppKit offers a key to the menu bar before the window's views, and SwiftUI leaves a background app's menu items with the keys they had: a background copy's key monitor hands each key to the window's views first, after the keys HQ takes itself, as an active app does (2026-12-01, T-866; one monitor: macOS runs local monitors in no set order, T-889) |
| AppKit in a SwiftUI page ✅ | An `NSTableView` with no scroll view of its own, inside SwiftUI's `ScrollView`, draws only the rows on screen and takes the click that activates the window. SwiftUI's `List` refused that click. Rows it keeps outside the visible rect must be refreshed too, or they show stale content when scrolled back |
| GitHub ✅ | `gh auth token` works; the real query returns review requests, the user's PRs and linked items. The API rejects a query with an unused fragment |
| Performance ✅ | 500 tasks and 30 sessions (`APP_SEED=large`, the UI test's last group), App Nap off: scrolling at trackpad speed 8 ms median per frame, a search keystroke about 25 ms (55 worst), a fold 5 ms, a move about 25 ms, every description shown at once about 50 ms. With the screen locked, App Nap's timer coalescing triples every measured stall: measure with it off. At rest on a copy of the user's data (`tools/perf.sh`, 2026-11-06): 0.2% CPU, about 90 MB, 3 MB of GPU memory; tool calls coming in at 7 a second, 2% CPU; launch flat at about 70 MB (`tools/launch.sh`) |

## 4. Architecture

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

- `HQKit` (its own package, so its tests build in seconds without the app): no UI. Task statuses, the task tree and its operations, the vault migration planner, front matter, markdown blocks and checkbox toggling, face specs (people and animals) and their palette, GitHub parsing and link rules, hook events and the session state machine.
- `Sources/HQ`: the app. `CockpitView` (the page), `SessionGrid` (`NSCollectionView`), `TaskOutline` (`NSOutlineView`), `ModalHost` (the sheet and its kinds), `Notices`, `Reminders` and `RemindersPopover` (pings, reminders, banners), `DesignKit/` (tokens and parts), `Agent/` (CLI and socket).

## 5. Model

### Task: `<vault>/hq/tasks/T-<n>.md`

```yaml
---
title: Retry budget for blob uploads
status: doing           # backlog | todo | doing | done
type: feature           # optional, older notes: kept as written, never set or shown (T-220)
project: Registry       # optional
tags: [perf]
parent: T-9             # optional: subtasks are their own notes
order: 3.5              # among siblings
done: 2026-11-04T16:20  # when it was done
doing: 2026-11-30T09:12 # when it last moved to doing, while it is (T-934)
links: [https://github.com/acme/registry/pull/418]
related: [T-34]          # tasks linked to it: "see also"
blocked: true            # Blocked: it can't be done now (T-372)
blocked_reason: Waiting on the CPU decision   # optional
blocked_by: [T-268]      # blocked until each is done
archived: 2026-11-16T10:20   # an archived story's top note, in hq/tasks/archive/ (T-471)
after: [T-270]           # the order the user means; nothing moves for it
sessions: [2f1c9e0a-…]
created: 2026-11-03
---
The description, in markdown. Older dated notes stay here as paragraphs.
```

- `n` is one above the highest key anything still names (a task, a link, Blocked By, After, a file or an artifact), the highest archived one and the highest HQ has ever seen on a task (`tasks.highestKey` in the preferences, raised at each vault scan and each delete, 2026-11-16, T-516): a deleted or archived task's key never comes back. All other keys and the body keep their exact text.
- `HQKit.TaskTree`: built from (parent, order), one list since v16 (2026-11-16, T-471); a missing parent or a cycle puts a task at the top level. Operations return the notes that change: insert after, insert first child, indent, outdent, move among siblings, drop (on a row: last child; between rows: sibling at that index; on the list's header: last top-level task), delete with the subtree. Never into its own subtree. Order is fractional: the midpoint between neighbors, the siblings renumbered when a gap falls under 1e-6.
- **One list** (v16, 2026-11-16, T-471; the board's columns went to two lists on 2026-11-04, a move retired since): the `list` key goes. `HQKit.TaskMigration.oneList` plans it once every task note is read (none in iCloud or mid-write); the background scan backs up `<vault>/hq/tasks` to `~/Library/Application Support/HQ/Backups/tasks-<date>.zip`, writes the plan to `onelist-plan.json` beside the store, then each note: a top-level task of the Backlog that is todo becomes `status: backlog`, the top-level tasks take one order (Tasks' first, then the Backlog's, each in its own), `list` goes. A quit mid-run: the next scan finishes the plan it wrote (a note it can't write yet stays in it), then removes it; a second run changes nothing. A note that still has `list` (written by hand) is moved the same way, after the others. `vault.log` says how many moved.
- **Backlog** (2026-11-16, T-471): a status at any level. A task turning doing takes the backlog tasks above it to todo, in the same Undo step; nothing else moves on its own.
- **The Archive** (2026-11-16, T-471): a top-level task with everything under it leaves the list for `<vault>/hq/tasks/archive/`; the scan lists `hq/tasks/` alone, so launch never reads nor lists it, and iCloud may evict its notes. The folder decides: a note there is archived; the story's top note also gets `archived:` with the time (a live note never has it: HQ drops it when it writes one). **By hand**: Archive (⌃⌘A, `hq task archive`), any status, one Undo step that puts it back in its place. **Archive All Done** (`TaskArchive.allDone`, 2026-11-16, T-537): every top-level task done with every task under it done, after the user confirms, as one Archive; nothing goes on its own. **Unarchive** (`hq task unarchive`, the Archive window): the notes come back, `archived` goes, the story at the end of the list, selected, the toggle that would hide it turned on; Undo of Archive puts it back in its place instead. The moves run on the note writer after any save queued before; until they land, a scan keeps HQ's copy. **Keys**: a new key is above every archived one (`archive.highestKey` in the preferences, raised at each Archive), so the archive is never listed for it. **The index**, `archive.json` beside the store (`ArchiveIndex`: per note its key, story, parent, title, status, project, tags, done, archived and the note's date; about 200 bytes each): read only when the Archive opens or `hq` asks (on the socket's thread, before the call runs on the main actor), checked against the folder's dates (a note changed in Obsidian is read again, one gone dropped, a missing index rebuilt from the notes), held in memory while used, written by the note writer at each Archive and Unarchive. Archived tasks are read only: `hq` refuses a change ("T-12 is archived: hq task unarchive T-12 first") and links to one hold nothing. **The window** (DESIGN.md §8; ⇧⌘A, the Tasks header, Quick Open's last row): opening it reads the index off the main thread and folds its text once (`ArchiveIndex.Searcher`), so a keystroke only compares; it holds the index until the Archive and the windows opened from it close. Only the cards on screen are made (one lazy stack, 50 stories, then Show More). An archived task's window reads its note as it opens. Unarchive and Delete there take the story out of what the window shows at once; the writer updates `archive.json` after the moves. `[[T-12]]` in other notes still opens an archived task: HQ opens a note by its name, never its folder, and Obsidian finds a name in any folder.
- **Blocked, blocked by, after** (2026-11-10, T-372): `HQKit.TaskFlow` works out each task's state from the tree and these keys, never stored: done; Blocked; blocked by a task not done; doing; later (in the backlog or under a backlog task, 2026-11-16, T-471: never ready; `hq` says "later: T-n is in the backlog", a tally counts it apart, "2 in the backlog"); held (under a task that's Blocked or blocked by one not done: a Blocked task holds what's under it, 2026-11-11); waiting (after a task not done); ready. A story's tally counts its leaves, held ones as blocked. A held row looks as it did: its holder shows the red edge or the chips; `hq` says "held by T-n" and leaves it out of Ready. A link to a task that's gone or done holds nothing; a link the tree already says (to a subtask) or that would go in a circle is refused. Marking a task done clears its Blocked. `hq task block`, `unblock`, `link --blocked-by | --after`; `task show` prints the tree with them.
- **Doing since** (2026-12-02, T-934): `doing` is stamped where a status changes (`editTasks`, a new task), in HQ and through `hq` alike: the time when a task moves to doing, unless the edit sets it (Undo puts back the old one); gone when it leaves doing, and written only while doing. A vault scan never stamps: a note set to doing by hand has no date, so its card shows no days. Tasks already doing when the key came take, once (`tasks.doingFilled` in the preferences), their last move to doing from hq's edit log (`TaskEditLog`, 7 days); the others stay undated until they move again. The card's count (DESIGN.md §7) reads the field against `now`, HQ's 30 s clock, so it rolls over at midnight with no timer of its own.
- **Nothing moves on its own** (2026-11-09, T-345): a task changes list or place only when the user moves it, or a session through `hq`. A done task stays where it is.
- **Review** is no status (2026-11-06): a note whose front matter says `status: review` reads as doing. On the first vault scan each open task still in Review gets an Updates row, "T-12 was in Review: <reason>", linked to it; its `review`, `review_by` and `review_at` keys go the next time HQ writes the note.

### Session (SwiftData `SessionRecord`)

A Claude `session_id` with its name (the latest of the user's rename in HQ, the name HQ gave a session it started, and a /rename in Claude Code (`custom-title`, kept as `renamed` so an old one never comes back over a later rename in HQ); else Claude's `ai-title`, else the first prompt), state, cwd, repo, branch, origin, pid and tty, and the cockpit's fields: `order`, `closedAt`, `faceSalt`, `faceID` (the session whose face it wears, after /clear), `links` (PR URLs it printed). Ended (SessionEnd, or the pid exits) sets `closedAt`; Resume clears it and appends the session to the grid.

One row per session (v15.1, 2026-11-16, T-485): a save that can't read the store writes nothing, a save stores a session once and removes a second row of it, and launch removes a session's other rows, the newest kept. Each logs to `store.log`. A launch whose read failed never deletes the rows its list lacks. Artifacts and seen records follow the same rules. SwiftData's change history, which HQ never reads, is pruned in the background 10 s after launch and every 6 hours, keeping the last hour (v15.2, T-486: the user's store went from 161 MB to 1 MB). `tools/perf.sh --check` budgets the store's size. Sessions are saved off the main thread (2026-11-20, T-683): on a context of their own, one save after another, the main context reading them only at launch; quit waits for the last save. A session's files (its repository, its transcript's titles, last reply and interrupt, Claude's record of it, a published page's title) are read off the main thread too, and land on it a moment later; `tools/io-lint.sh` knows HQKit's readers.

Logs (`~/Library/Logs/HQ/<name>.log`, `AppLog`; 2026-11-16, T-512): written on one background queue, flushed at quit. A line that repeats the one before is counted and written once, "(the line above N more times)", when another comes; a log past 1 MB keeps its newest half. Before, one repair line repeated per duplicated session row filled `sessions.log` with 222,000 lines. **Hangs** (2026-11-20, T-683): a thread of its own (`HangWatch`) pings the main thread every 250 ms; when it stays silent 2 s, HQ samples itself (`sample`, 2 s every 10 ms) into `hang-<time>.txt` beside the logs, the last 10 kept, and `hangs.log` says how long the stall held once it ends. A banner click writes its steps to `window.log`: when the main thread got it, the activation, the center shown. `notices.log` (2026-11-20, T-705): each banner shown or skipped and why (its terminal has the focus, Ghostty not in front, no access, macOS refused it), and each ping read and by what (a look at its terminal, a click on its face or its banner, its window's Done, its next prompt, `hq ping --clear`). `drags.log` (2026-12-01, T-716): each session drop (onto a card, a team card or a team row, or a place) and each drop menu choice, with the ids and names, where the session went and where it was, or why nothing changed (refused, the target ended, Cancel).

Teams (v14, 2026-11-11): `parentID`, the session that started it (`hq session new` from a session, Start a Session with a Parent, Move Under), and `role`, the name of the role note it started with. HQKit's `SessionTree` reads the teams: a parent that isn't there, or a loop, reads as top level; the grid shows the top-level sessions, and a closed one stays, faded, while a session under it is open, then leaves with the last one for Closed Sessions. Closed Sessions reads the same tree (2026-11-24, T-770): `closedGroups`, each team's closed sessions under its root, open or closed (`SessionTree.root`), the team that closed last first; its search (`closedQuery`, as `archiveQuery`, not stored) matches a session's name, tasks, role and folder. After /clear the new conversation keeps its parent and role and leads the sessions the old one started. Move Under and Make Root take Undo; a session never goes under its own team. The grid orders the top-level sessions by their `order`; a team's sessions keep theirs among their siblings. A drop between cards or rows, Move Above, Move Below and ⇧ with the arrows place a session under a parent (none: the grid) before or after a sibling, renumbering that parent's sessions 1, 2, 3…: one Undo step that puts back every parent and order it touched (`placeSession`). The team shown open (`openTeam`, one at a time) isn't stored.

What a running session runs on (v15, 2026-11-13, T-446, T-475): `model`, `effort` and `contextTokens` (input, cache and output tokens of its last reply, what its next turn starts from), read from the last reply of its transcript's main thread on each prompt, each Stop, each write while it runs (at most once a second) and at launch; not stored. A session HQ starts holds, until its first reply, the model and effort it started with, else Claude Code's own from its settings (T-930); with no model known, the card shows none of it. Model ▸ and Effort ▸ type `/model` or `/effort` in its terminal, only while it waits for its next message.

Task ↔ session links live in the task notes (`sessions:`), many to many. They are made by `hq` commands from a session, Start Session on a task, a task dropped on a card, and Link to… in a modal.

### Role: `<vault>/hq/roles/<Name>.md`

```yaml
---
color: indigo           # a label color; HQ writes it, as `line`
line: Leads a story and keeps its task tree small and current. Never writes the code.
model: opus             # the model and effort its sessions start on (v15, T-446); none: Claude Code's own
effort: xhigh
---
You lead a story: the task you were given and everything under it. …
```

(v14, 2026-11-11.) The note's name is the role's, unique with case ignored, and its body is the text a session started with it gets (§7). Read at each vault scan like files, so an edit in Obsidian reaches HQ; every change in HQ or `hq` writes the note (a rename renames it and the `role` of the sessions that have it; Delete sends it to the Trash, with Undo; other keys keep their text). Leader and Worker ship with HQ: each is written once, when its note is missing (`roles.shipped` in the preferences remembers it, per vault), so one the user deletes stays deleted; Restore Default brings back a shipped role's color, line, text, model and effort. Its `model` and `effort` (v15, 2026-11-13, T-446) are what a session started with it gets (`claude --model --effort`), unless Start a Session or `hq session new` says otherwise; none: Claude Code's own. Leader ships on Opus, xhigh; Worker on Opus, high. A session whose role is gone keeps the text it started with and loses the chip.

### File and artifact

Files are notes under `<vault>/hq/files/` with `sessions:` and `tasks:` in their front matter. Artifacts (`ArtifactRecord`) hold the URL, title, session and `tasks`. A file written or an artifact published by a session is linked to the session, and to its task when it works on exactly one.

### Projects

A project is a name (compared by `projectKey`: letters and digits, case ignored), its color, its folders and its GitHub repositories (`projects.links` in the preferences: the first folder is where new sessions start; one folder from before T-863 reads as a list of one). Default is what matches no project; its name is `projects.defaultName`. A session may name its own (`project` in its record: Session › Project ▸, `hq session new --project`). Rename and delete (`renameProject`, `deleteProject`; a rename onto a name in use merges) rewrite the `project:` of tasks, files and archived tasks (those on the note writer, `Vault.setArchivedProject`, the Archive's index too), artifacts and sessions, and move the links, the color and the place in the filter: one Undo step. `ProjectLookup` gives every item one project (DESIGN.md §3, first match wins); `ProjectFilter` (HQKit: All, Hiding a set, Only a set of keys, Default's the empty key) is `projects.filter` in the preferences, and one predicate (`inShownProjects`) feeds the page's lists, the center, the counts, banners, who waits, Focus ▸ and Quick Open (2026-12-01, T-863). One lookup per change of the sessions, tasks, files, artifacts, PRs or links (`projectLookup`, its maps built once and each key found once) and the pings and reminders it shows cached until they or the filter change: a view's render or a session's update never scans every session and task per notification, which froze HQ 78 s (2026-12-01, T-867; the self-test holds a budget on a large store).

### Pings, reminders and seen

`reminders.json`, beside the store, written by the app only (2026-12-01, T-893; v19's `notifications.json` is read once, moved over and kept as `notifications-v19.json`: its reminders and a session's unread ping of the last day come along, a review put Later becomes a reminder on its PR, an unread GitHub row seeds its PR's read mark, the rest goes, `notices.log` says how many): the rows (`Notice`: kind session, a ping, or reminder; level important or update (a reminder is stored important and its level read nowhere since T-921: every due one gives a banner); its source, the session; the text; how many pings it took the place of and their texts; its links as selection keys; when; when read or done; when due, while to come; a reminder's own project, set from the one project the filter shows as it's made, renamed and deleted with it, T-916), when the user last looked at who waits (it breathes for what came after: HQ coming to the front, a click on a face), the keys of the review requests that had their banner (kept 30 days, longer than the longest lookback, so no banner repeats). Read pings and done reminders go after two weeks. A session's latest unread ping is set on it (`SessionItem.ping`, not stored) whenever the sessions or the rows change. Who waits = the sessions that wait on the user and the pinged ones (due reminders stay on the Reminders button, T-919); `hq status` reports it as `waiting`.

`SeenRecord(key, seenAt)` keeps what the user acknowledged: `read:<url>` (what the user last read on a PR or an issue, T-893), `dismiss:<url>` (Dismiss, out of the Review group until the user's review is asked again; older `review:` records are unused) and `blink:<session id>` (a card stops breathing until its next state). Sessions keep their own unread flag (done after Stop, until the user opens them, or looks at their terminal: while Ghostty is in front, HQ reads its focused tty every 2.5 s and a done session on it is read). Nothing else is new or seen.

### GitHub

`gh auth token`, kept in memory, fetched again on a 401. A poll asks for PRs that request the user's review directly (`user-review-requested:@me`, not team requests), the open PRs they reviewed, their own open PRs, and the PRs and issues linked to a task, a session, an unread mention or reply on GitHub or the open modal (`resource(url:)`, up to 60 a poll, 2026-11-11: first the ones never read and those of the modal, open tasks, live sessions and unread mentions, up to 40; then the others, done tasks' newest first, least recently asked first, so every link comes in turn; a merged or closed one is asked again once a day; what a poll doesn't ask keeps its last answer); with each PR, its head and base branches (a PR whose base is another's head is stacked on it, T-570), its last 5 comments and its reviews, each author with its type, to tell bots apart, and its checks counted by state with the review checks asked by name (T-871). Only the user's own PRs ask the comments' and reviews' text and the first 30 checks' names, which their rows count as new (2026-12-01, T-872: comment text was 80% of a poll's 3 MB, bots' plans and logs, and with the check names a third of GitHub's time); a connection asked twice costs twice, so they are one fragment with or without them, not two spread together. Every PR shown whose checks failed has its failing checks named (2026-12-01, T-870): after a poll, the failed PRs whose last commit HQ hasn't read them for (`pickFailing`, 20 at most) are asked in one query, their last commit's first 100 checks with each one's workflow, or its app (`failingQuery`, 1 point, within the budget's test); kept by commit (`githubFailing`, not cached), so a poll that finds nothing new asks nothing. GitHub stops a query at 10 s, and all of it in one ran past that (2026-11-10). So a poll is several GraphQL queries sent together: each search alone, then the linked items 20 at a time. If one fails, the poll fails and keeps its last answer, and the log says why. Every 2 minutes while HQ's window is on screen (in front or not: the user keeps it beside Ghostty, T-366; every 60 s until 2026-11-10, when a poll took GitHub several seconds of the 60 s of GraphQL time it allows a user each minute), 5 minutes otherwise. Between polls while the window is on screen, every 30 s, a change check (2026-12-01, T-872: 1 point, about 3 s of GitHub's time) asks the three searches' PRs with only their `updatedAt`, last commit and checks' state, and `/notifications` with its ETag (a 304 costs no request); a PR or a thread that moved polls at once, so a change shows in about 20 s, 40 s at worst, where it took 1 to 2 minutes. Its baseline is the last poll's own answer. Each query asks `rateLimit { cost }` and the log says a poll's points, size and time; `GitHubQuery.points` counts a query's points by GitHub's formula and a test holds a poll to `pollBudget` (10; 9 on 2026-12-01). When it becomes active or comes back on screen, only if the last poll started a minute ago or more (2026-11-11: not at every click into HQ); 5 s after a PR's page closes or sends a form (a review submitted). After an error it backs off (doubling, up to 30 minutes), and only that retry and Refresh ask until a poll works. GitHub's rate limit, read from each answer's headers: below 100 points left, or told to wait (`retry-after`), no poll nor change check before the reset, and the Refresh button's tooltip says until when. A poll's answers are read and compared, and the cache written, off the main thread (`HQKit.GitHubPoll` holds the pace). PR ↔ session: a PR URL in the session's Bash output, or a PR whose head branch and repository match the session's. PR ↔ task: the task's `links`. **What's new** (2026-12-01, T-893): each PR or issue HQ knows has a read mark in the seen records (`read:<url>`, set to now when first seen, to just before its thread changed when GitHub says it's unread); its row counts the activity by people after the mark and after the user's own last word (`newActivity`). After each poll, `/notifications` (participating, unread only) is read whole and kept in the cache (`GitHubSnapshot.threads`): a thread gone from it since the last answer was read on github.com, and its mark moves to now; a mention or a reply on an issue keeps the comment that made it unread (one REST request per new one), the PR query asking no issue's comments. HQ never marks anything read on GitHub. Test runs use fixtures (`HQ_GITHUB=fixtures`).

### Slack

A user token pasted in Settings › Slack, kept in the Keychain (`io.github.co42.hq.slack`); read-only (T-312). A Slack permalink (a message, a reply in a thread, a channel: `SlackLink` in HQKit) on a task's `links` or a reminder's links is its own kind of link (`ModalRoute.slack`) and opens as a click on it does: the browser hands it to the Slack app at the message, the thread or the channel (T-335). HQ reads what it points to once, when it's linked or at launch: `conversations.info` (the channel's name; none in a direct message), `conversations.history` or `.replies` (the message), `users.info` (its author); kept in `slack.json` beside the store. It follows no conversation and polls nothing. New Task… and New Reminder… take the Slack link on the clipboard, each time until × drops that copy: HQ asks the pasteboard whether it holds a link (`detectedPatterns`, no prompt) and reads it only then. Test runs use fixtures and never reach Slack. The plan for the rest (a safety net for unread messages, Make Task from any row): "Slack in HQ plan" in HQ's files, T-297.

## 6. Sessions

- **Discovery**: a session appears with its first hook event. Its transcript is read best effort for the name only.
- **Open**: running in a Ghostty terminal (matched by `tty`): `focus` it; a background session (`claude --bg`: `claude agents --json` lists it with `kind: background` and the handle it takes) has no Ghostty terminal: the only Ghostty terminal titled with its name (after Claude's status glyph) whose tty runs Claude, since an agent-view viewer shows no session in its arguments or sockets; else its modal; running elsewhere: say so; ended: a new Ghostty tab with `claude --resume <id>`, typed then Return. Close Session: `/exit` in its terminal, or `claude stop <handle>` for a background session, run as the session's own Claude binary.
- **Empty sessions**: a session with no prompt, name, title, link or task is off the grid while it runs outside Ghostty, and its record goes when it ends (and at each vault read for one that ended before): the claude daemon's spares (`~/.claude/daemon.log`: `bg claimed-spare … (spare)`, then `killed`) run the plugin's hooks like any Claude.
- **Start**: from a task, a PR or New Session…: a name, a folder and a first message, then a Ghostty tab running `claude --session-id <uuid> --name '<name>' "$(cat '<prompt file>')"`. hq knows the id up front, so the card and the task link exist from the start. A session started under another opens as a tab in that one's Ghostty window (the window that has its tty), else in the front window (v14). The form also takes a role, a parent and a **History** (v14, T-408; it replaced Fork): with a history, `claude --resume <history> --fork-session --session-id <uuid> --name '<name>'`, the same way, so it starts with that session's conversation so far and still gets its own role, task and first message. Start Session from Its History… fills the form with that session as History, its parent and role, and its name marked ⑂.
- **Close** (2026-11-11): a running session at its prompt (idle, done, failed) gets `/exit` and Return typed into its terminal; a working or compacting one gets Escape first, which stops the turn, then `/exit`. One that waits on the user gets no keys, since Return would answer its prompt: HQ says so and offers Focus. **Background tasks** (2026-12-01, T-830): quitting stops the ones its Claude runs (Bash `run_in_background`, background agents, monitors), and Claude's `/exit` asks first ("Background work is running": 1. Exit and stop tasks, 2. Stay, Esc). HQ counts them from the transcript, best effort and read on from where it last stopped, off the main thread, as it changes and at launch: each launch leaves an id in its tool result (`backgroundTaskId`, a Monitor's `taskId`, an async Agent's `agentId`), each end a `<task-notification>` with that id or TaskStop's `task_id`; a Claude that quits ends them all. With some running, Close Session and Restart Session ask before any key, and their forced form types "1" (not Return: focus can start on Stay) if Claude still runs 1.5 s after `/exit`. The net for what the count misses: a Claude still running 3 s after `/exit` asks the user without a count (Cancel types Esc); from `hq`, HQ types Esc and the session reports `keptRunning`, which `hq session close`, waiting for it to quit, turns into its failure. Once its Claude has quit, the terminal closes (its tab with it when alone), if that happens within 15 s: a `/exit` that didn't take never closes the terminal later. A card whose Claude never reported (no pid, no transcript: a start or resume that never ran) has nothing to resume and goes; an ended card still on the grid goes to Closed Sessions.
- **Restart** (2026-11-16, T-454): `restartSession` only at the prompt (`canChangeRun`): the input emptied and `/exit` typed, its pid kept in `sessionRestarts`; when that pid exits, the card keeps its place (no `closedAt`) and `claude --resume <id> --model --effort` is typed in the same terminal, then watched as any start (T-507). Versions: `ClaudeVersion` (HQKit) reads the installed one from where `~/.local/bin/claude` points and a running one from its executable's path (`…/claude/versions/<version>`), never from Claude Code's files; checked at launch, on SessionStart and every 10 minutes, off the main thread; one notification per version (`claude.notified` in the preferences).
- **Not started**: at launch, a card whose Claude never reported and that HQ started over a minute ago goes. A resume whose tab doesn't open puts the card back in Closed Sessions. While HQ runs (2026-11-16, T-507): a tab HQ opened whose Claude sends no hook within 30 s gets its command typed again (Control-C first) when `ps -t <tty>` shows no `claude` process (T-887), then after 30 s more `startTrouble`, `didntStart`, or `notReporting` when it shows one; not stored, cleared by any hook. The scripts return the new terminal's tty, and wait for its shell (its `pid`) before typing.
- **Gone at launch** (2026-11-16, T-505): the store keeps a running session without `closedAt`, so the ones `reviveSessions` closes because their Claude no longer runs are the ones open when HQ quit: `offerReopen` keeps them in a `ReopenOffer` (ids, date) in the preferences, merged with one under 24 h old, for Closed Sessions' Reopen All. A session open at launch that ends in its first 15 s joins it too (`endedAtLaunch`): its SessionEnd was kept by `hq hook` while HQ was off and replays, or its Claude was still quitting (HQ quit before Ghostty; 2026-11-16, T-505). One HQ closes itself (Close Session) doesn't.
- **/clear** (2026-11-11): Claude ends the session (SessionEnd `clear`) and goes on under a new `session_id` (SessionStart `clear`, same pid). The new id takes over the card: its place, face, name, PR links and the tasks it works on that aren't done (it takes the old id's place on them, 2026-11-24, T-758), so its `hq` task commands work as before; the old id stays linked to its done tasks, out of Closed Sessions at rest (`clearedSessions`: ended, and a later conversation of its card started after it; its search looks in them too, `searchableClosed`, 2026-12-02, T-932). `faceID ?? id` names the card (`cardID`): a list of a task's or a PR's sessions leaves out an ended one when a later conversation of its card is in it (`oneCardEach`), and each vault read repairs a task that lists both, keeping the later one, in sessions.log (`repairContinuedSessions`). A move named by an id the page showed (a drop that began before the /clear, a menu open across it, `hq session edit` with the old id) acts on the session continuing that card (`currentID`, 2026-12-01, T-716): `setParent`, `placeSession`, `canDrop` and `canPlace` take their ids through it.
- **Subagents**: a subagent's or teammate's events carry `agent_id`. A wait remembers which thread raised it (none: the main thread), and only a tool event from that thread ends it; a subagent's tool event doesn't end a failure or a compaction either. Stop, a prompt and an interrupt end any wait.
- **Replay**: an event `hq hook` kept while HQ was off is older than any live one. Replayed after a live event that already moved the session, it changes nothing but the PRs and pages it adds.
- **Interrupted**: Esc or Ctrl+C in the terminal sends no Stop. HQ reads the transcript's "[Request interrupted by user…]" (best effort) and a working or waiting session goes idle. A prompt cancelled before any answer (or while Claude thinks, or blocked by a hook, or a queued one cancelled) leaves nothing in the transcript (2026-11-11, T-371): while a session works, HQ reads Claude Code's own record of it every 2 s, `~/.claude/sessions/<pid>.json` (best effort, its format is internal), and a session whose Claude says `"status": "idle"` goes idle once that and Working have both held 3 s, so a Stop just behind wins. Each one is logged in `sessions.log`.

| Event | State |
|---|---|
| SessionStart | idle |
| UserPromptSubmit, PreToolUse, PostToolUse, PostToolUseFailure | working; a subagent's tool event ends no wait it didn't raise, no failure, no compaction |
| PreToolUse AskUserQuestion / ExitPlanMode | needs you: question / plan, until a tool event from the same thread, or Claude's record says it no longer waits (below) |
| PermissionRequest, Notification `permission_prompt`, Elicitation | needs you: permission, unless already question or plan, until a tool event from the thread that asked, or Claude's record says it no longer waits (below) |
| Stop | done, unread until the user opens it, looks at its terminal or sends the next prompt; it notifies nothing |
| StopFailure | failed |
| PreCompact → PostCompact | compacting → the previous state |
| SessionEnd (`clear` too: see /clear), pid exit | ended |

**Answered in the terminal** (2026-11-20, T-691): no hook says a question, a plan or a permission was answered, and an approved command runs with no tool event until it ends. While a session waits, HQ reads its Claude's record (`~/.claude/sessions/<pid>.json`, every 2 s, off the main thread, best effort): Claude writes `"status": "waiting"` while a dialog waits on the user; a known status other than waiting written after the wait began ends it: `busy` or `shell` (a command runs) to working (approved, answered), `idle` to idle (refused, the turn over); a status HQ doesn't know changes nothing. A record from before the wait answers nothing.

Known gap: Esc or an interrupt with no record to read sends nothing, so the state holds until the next event. Cards show how long a state has lasted, so a stale one is visible.

## 7. Claude integration

Plugin `plugin/`, bundled into `HQ.app/Contents/Resources/Plugin` by `build.sh` and installed globally from there (`tools/install-plugin.sh`, also Setup › Install). Claude Code runs it from its own copy per version: a change under `plugin/` needs a version bump in `plugin.json` and `tools/install-plugin.sh`, and reaches sessions started after that.

- `hooks/hooks.json`: the events above → `${CLAUDE_PLUGIN_ROOT}/bin/hq hook`, timeout 2 s. PreToolUse matcher `AskUserQuestion|ExitPlanMode`; PostToolUse unfiltered (artifacts, PR URLs).
- Skills, without `allowed-tools`, two since plugin 0.10.0 (2026-11-11: the start text names both, and a rule lives in one place): `hq` (doing the moment work starts, each subtask too; a task read with its subtasks before the work and again between pieces; the description one current document, changed one part at a time; a project on every task; what the user must check stays doing with an `hq ping`, and they move it to done; new tasks todo, `--status backlog` only when the user says Backlog or later; links on the task they're for; since 0.13.3 every wait on the user reaches them: AskUserQuestion when they decide, `hq ping` when they act, news in the task's Status (T-893); `hq remind`; Blocked and blocked by, unasked, the moment a task waits; since 0.11.0 the sessions it starts, under it and reporting to it, `hq ls roles` before `--role`, `--beside` for a handoff), `hq-files` (notes linked to their task, named by `file new`; `--important` when one waits on their read). The start text says which to load before what, and names a reminder due on the session's tasks.
- **The start text** (SessionStart's stdout, at every source: startup, resume, clear, compact, fork; the hook has no matcher): HQ's lines (it tracks the session, its tasks, the session that started it, which it reports to and messages with SendMessage by its name, how many sessions it started, the skills), then its role's line and text, read from the note at that moment, so an edited role reaches its sessions when they next resume or compact. Claude Code takes 10,000 characters from a hook; past that it hands Claude a file and a 2,000-character preview (checked 2026-11-11). So the whole stays under it: a role's text up to `roleTextLimit` (8,000, where the role editor warns) reaches whole beside HQ's longest lines, and a longer one is cut with a line that says `hq role show` prints it whole. With HQ off, the hook prints nothing: the session starts without them.
- `bin/hq` runs the linked binary; for `hook` it exits 0 even while the link is missing (a build in progress).

```
hq status                                      # whether HQ runs, its build and since when; needsYou, updates, how many sessions, tasks, files, artifacts
hq ctx [--all]                                 # this session's role, who started it, its tasks, every session it started and theirs, closed ones too (role, state, task), what is doing in its project (--all: everywhere), recent files, other sessions
hq ls tasks [--backlog] [--search words] [--archived] [--parent T-n] [--project p] [--tag t] [--all]   # todo and doing; --backlog adds the backlog, --all every status, --search any status; --archived the Archive's stories, newest first
hq ls sessions [--here] [--tree] [--all]       # --here: the sessions whose folder is in this repository; --tree: each team under its top session; --all: closed ones too, in their teams
hq ls prs | files | artifacts | projects | reminders | roles   # projects: each, then Default, with hidden when the Projects menu hides it
hq ls reminders [--all]                       # due, then to come; --all adds the done ones
hq project edit Name [--folder dir,…] [--add-folder dir] [--remove-folder dir] [--repo owner/name,…] [--add-repo r] [--remove-repo r] [--rename New]   # a name in use merges; archived tasks follow
hq project delete Name [--into Other] [--yes]  # what names it moves to Other, else Default; without --yes: what would move
hq project show Name,… | --all                # the Projects menu (T-863), only when the user asks; Default names what matches no project
hq project hide Name,…
hq project only Name,…
hq task add "Title" [--project p] [--tag t] [--parent T-n] [--status s] [--link item,…] [--body -]   # first in the list; a subtask goes last under its parent, in its project
hq task move T-n [backlog|todo|doing|done] [--before T-m | --after T-m | --first | --last]   # any level; doing takes backlog parents to todo; review is refused, pointing to hq ping; a place drops it there as a drag does, in T-m's list, one history entry
hq task archive T-n                           # a top-level task with its tree, to the Archive (only when the user asks)
hq task unarchive T-n                         # an archived story back, first in the list; task show reads an archived task, read only
hq task edit T-n [--title …] [--body - [--force]] [--section S --body - | --section S --clear] [--clear] [--replace old --with new] [--project p] [--add-tag t] [--remove-tag t] [--parent T-m|none]
hq task tick T-n "start of the item" [--untick]   # one checklist item; prints "2 of 4 ticked"
hq task show T-n [T-m …] [--deep|--brief|--body]  # parents, reminders, description, subtasks (--deep: their descriptions), links; no paths
hq task link T-n <url | T-m | session id | note name>
hq task unlink T-n <the same item>
hq task delete T-n [--yes]                     # with its subtasks, to the Trash; without --yes: what it would delete; a note that won't go fails it, nothing deleted
hq task history T-n                            # what sessions changed in it through hq, the last 7 days
hq task undo T-n [--yes]                       # put back every task its latest hq change touched
hq file new "Title" [--task T-n] [--body -]    # "<date> - Title"; a dated title keeps one date
hq file write <name> [--body - [--append]] [--section S --body - | --section S --clear] [--clear] [--replace old --with new]
hq file show <name>                            # its name, path or title
hq file delete <name> [--yes]                  # to the Trash; without --yes: what it would delete; fails when the note won't go
hq artifact add <url> --title t [--date d] [--task T-n]     # one HQ didn't capture; a ?sk= share key is dropped
hq session new "Name" [--task T-n] [--role R] [--parent <session> | --parent none | --beside] [--history <session>] [--cwd dir] [--model m] [--effort e] [--message -]
                                               # from a session: under it, in its Ghostty window, its tab opened behind (Ghostty keeps the front, the window its tab); --beside: at its level (a handoff)
hq session edit <session> [--name "…"] [--parent <session>|none]   # Rename… (running: /rename typed at its prompt; ended: in HQ; waiting or working: refused), Move Under, Make Root; never under its own team
hq session show <id>                           # its id or 6 characters of it; --parent and --history take a name too
hq session close <session> [--force]           # one under this session (any depth), as Close Session: input emptied, /exit; refused while it waits on the user, and while its Claude runs background tasks unless --force; waits up to 8 s for Claude to quit, and fails when Claude asks about background work instead (HQ presses Esc)
hq session clear <session>                     # one under this session at its prompt, as Clear Conversation: input emptied, /clear; it goes on under a new id on its card
hq session resume <session>                    # a closed one under this session, as Resume: a new tab in its parent's Ghostty window, behind, its place in the team kept
hq role show | new | edit | delete <name>      # new and edit: [--name n] [--line l] [--color c] [--model m] [--effort e] [--body -]; delete: to the Trash, without --yes what it would do
hq ping "…" [--link T-n,<url>,…] [--task T-n]  # the session waits on the user (T-893): its card Pinged, its face in who waits, a banner; --clear ends it
hq notify --important "…"                      # hq ping's old name for one release; plain hq notify is refused: news goes in the task's Status
hq remind "…" --at <when> [--link …] [--task T-n] # Later until <when> (16:00, in 2h, tomorrow at 15:00, friday 3pm); a word it doesn't read is refused, the reply says the time it read
hq reminder done|delete <id> [--not-mine]  # one this session set; the id's first 8 characters do; hq notification done|delete its old name for one release
hq hook                                        # used by the plugin
```

Every action the UI has on a task, file or artifact has its `hq` command, and every command that changes a task goes through the same check that the session is on it (`--not-mine` otherwise; a needless `--not-mine` is answered "T-12 is yours already" on stderr, so it doesn't become a reflex). `hq help --json` is the commands' schema, each with the shape of its result (`output`, the `JSON:` line of `hq help <command>`): `tools/docs-lint.sh` checks the docs, the skills, the help texts and the hook's start text against it.

What sessions read: the text output is short and has no vault paths (a note goes by the name `hq file show` takes); a list cut at its page ends with `50 of 112: --limit 200, or --offset 50 for the next` (tasks under `--search`, `--project` or `--parent` aren't cut); `-q` prints only the key of what a command made or listed. The parser takes `--name value` and `--name=value`; a list option (`--link`, `--tag`, `--task` on notify) given twice keeps both, any other given twice with two values is refused; an empty argument says so ("`<task>` is empty: check the variable you passed"); `-` reads stdin for `--body` and `--message` only. A retired flag (`--type`, `--now`, `--reason`, `--overview`) answers one line on stderr and the command runs; one a newer flag replaced runs as it (v16: `task add --backlog` as `--status backlog`, `task move T-n todo --list backlog` as `task move T-n backlog`, `--list tasks` dropped); a retired command says what replaced it, and runs it when it can (`hq link <item> <task>` runs `hq task link`). <!-- docs: ok names the retired flags and command hq still answers -->

Partial edits: `task tick`, `task edit --section` and `--replace` change one part of a description and keep every other byte; each fails when its target isn't there, or `--replace` finds it more than once. `task edit --body` alone replaces it all, and is refused (`stale`) when the description changed since this session last read it: `task show` (with its description) and the session's own writes record what it read, per session and task, in memory; `--force` writes over it. An empty `--body` (a stray `<<< ""`) is refused, naming the section (T-817): `--clear` empties on purpose, a section with its heading, or alone the whole text. `file write` takes the same `--section`, `--clear` and `--replace`.

Builds: every reply carries the running app's build (`app`), fixed at launch. When it is older than the `hq` binary on disk (a release installed, HQ not restarted), `hq` says so once per session on stderr.

**The socket is one HQ's** (2026-12-01, T-715): before binding, the app asks it for `status`; when another HQ answers within a second it leaves the socket alone and quits ("quit: another HQ answers on its socket" in `launch.log`). Every 5 s it checks the file: gone, or replaced by one nobody answers on, it binds it again; one another HQ answers on stays that one's, said once in `sessions.log`. A test copy (`build.sh --dev`) has its own bundle id, `io.github.co42.hq.dev`, so a launch by bundle id (a banner click, a reopen, a login item) never picks it, and started as the app without `APP_STORE` it quits before reading anything, saying so in `launch.log`. `launch.log` also has each launch of the user's HQ: its path, version, the app whose open event started it and its parent. Every tool that starts a test copy stops it when it ends, fails or is interrupted (`tools/watchdog.sh`, `launch.sh`, `perf.sh`); `check.sh` warns when one still runs at its end.

`hq hook` reads stdin, adds Claude's pid, its tty and whether Ghostty is an ancestor, sends the event over the socket with a 1 s timeout and exits 0. The app reads the whole request before it runs on the main thread, so an event whose hook gave up still lands; only its reply is lost, and a reply written to a socket whose reader left fails with EPIPE: the app and the CLI ignore SIGPIPE (2026-11-20, T-686: one killed HQ after a main-thread stall). With nothing listening (HQ is off) it appends the event, without what HQ never reads (tool output, file contents), to `pending-hooks.jsonl` beside the store (`HookSpool`); the app replays it at launch, and again 3 s later, keeping every state event, the tool calls it reads something from and each session's last tool call, older than 7 days dropped. Commands find their session from `CLAUDE_CODE_SESSION_ID`. Commands from the socket don't register Undo, and nothing they change notifies on its own: a session tells the user with `hq ping`. `hq ping` without `--link` links the session's open tasks and what it made since its last ping; a second one before the user reads the first takes its place.

## 8. Iterations

The cockpit was built in one go from the T-46 plan (2026-11-04). Since then HQ grows by iterations: a story task "HQ - Iteration vN" whose subtasks are the work, built on a branch `vN` and shipped in batches the user tries in their own HQ. [ITERATION.md](ITERATION.md) says how one runs, from start to release to close; [RELEASE_NOTES.md](RELEASE_NOTES.md) says what each version shipped.

## 9. To check during the build 🔍

- `hq hook` latency with the app binary as CLI. Over ~30 ms → a Foundation-only `hq-hook` target.
- Ghostty ids across a Ghostty restart; `focus` when Ghostty is on another Space.
- Gap feedback in a view-based `NSOutlineView` inside SwiftUI's scroll view: `.gap` is on and every drop lands right in the UI test, but the parting rows and the drop highlight need a look with a real drag (synthetic drags don't draw).
- GitHub's limits over a working day: a poll's few queries every 2 minutes and a change check every 30 s on screen (about 15 s of GitHub's 60 s a minute, 2026-12-01), beside the user's sessions' own `gh` calls.

## 10. Risks

| Risk | Mitigation |
|---|---|
| SwiftUI page plus AppKit outline and grid: scrolling and sizing | No inner scroll views; each reports its height; checked with `APP_SEED=large` |
| Inline editing fights drag and selection | Drag starts outside the field editor; a click on the title edits |
| The real vault migration | Backup first, idempotent planner, tested on a copy, only keys HQ owns |
| GitHub rate limits or outages | A few small queries every 2 minutes, a 1-point change check between, a poll held to 10 points by a test, back-off, cached data, a quiet banner |
| Sessions started with the old plugin | Hook protocol unchanged; they keep reporting |
| Transcript format is internal | Best effort; hooks are the source of live data |
| iCloud vault: sync delays, conflict copies | FSEvents plus a rescan when HQ becomes active; `* 2.md` conflict copies never indexed twice; notes iCloud evicted are asked for at once and read as they arrive, the launch reading none of them |

## 11. Repo

```
hq/
  CLAUDE.md  PLAN.md  DESIGN.md  ITERATION.md  RELEASE_NOTES.md  README.md
  Package.swift  build.sh  Info.plist.in
  Icon/              AppIcon.icon (Icon Composer); compiled into Resources/ (not in git)
  Sources/HQ/        app: App.swift, Views/, DesignKit/, Agent/ (CLI + socket), Ghostty.swift, GitHub.swift, Snapshot.swift, SelfTest.swift, UITest.swift
  HQKit/            its own package (swift test --package-path HQKit), no UI: model rules, front matter, markdown, faces, GitHub parsing, hook events, state machine
  Vendor/mermaid/    mermaid.js 11.17.2 and its MIT license, copied into the bundle by build.sh
  Vendor/phosphor/   the Phosphor icons KitIcon names (bold, fill) and their MIT license, compiled into DesignKit/PhosphorIcons.swift by tools/vendor-phosphor.sh
  HQKit/Tests/       unit tests and GitHub fixtures
  plugin/            .claude-plugin/plugin.json, hooks/, skills/, bin/hq
  .claude-plugin/marketplace.json
  tools/             check.sh (every check), snap.sh, selftest.sh, uitest.sh, grid-lint.sh, perf-lint.sh, io-lint.sh, docs-lint.sh, check-layout.swift, perf.sh, launch.sh, install-plugin.sh
```

## 12. AppKit inside SwiftUI, Swift 6 at AppKit's edges

Clicks that land nowhere, rows that vanish and crashes at these seams came back in nearly every iteration up to v8. The fixes that held:

| Where | Do | Because |
|---|---|---|
| An AppKit view hosted in the page (the outline, the session grid) | its container sets its frame in `layout`; never edge constraints | constraints stopped following the container: rows past an opened fold took no clicks (T-207) |
| An AppKit view hosted only to measure or reach the window (`ClipWidth`, `WindowAccessor`, `noInitialFocus`) | its `hitTest` returns nil | a click on the page's empty space hit it, not the page (T-535) |
| A table or collection inside SwiftUI's scroll view | its `enclosingScrollView` is nil; no scroll view of its own | it laid itself out to the page's scroll view and put cards past the edge (T-255) |
| A control that acts on the press | AppKit takes the mouseDown and its release | a SwiftUI ancestor saw the mouseUp and unselected the row (b75d851) |
| A single click beside a double-click | `ClickTarget` or `SelectOpen`, never `onTapGesture(count: 2)` | SwiftUI holds the single click for the double-click interval |
| Rows during a drag | change nothing until the drag ends | a row change during a gap drag crashed in AppKit |
| Undo | one grouping per event, closed by AppKit | a manual `endUndoGrouping` crashed |
| KVO, notifications, timers, WebKit and `UNUserNotificationCenter` delegates, called on the main thread | a `nonisolated` method or closure, then `MainActor.assumeIsolated { … }` | the module's default isolation is the main actor |
| A completion called on a background queue (`NSItemProvider` loads) | never `assumeIsolated`; hop with `Task { @MainActor in … }` | `_dispatch_assert_queue_fail` |
| AppleScript, file reads off the main thread | `nonisolated static` functions on value types marked `Sendable` | |
| A method passed as a value (`.map(model.f)`) | a closure: `.map { model.f($0) }` | the method reference loses its isolation |
| An observer to remove | `isolated deinit` | |
| A cache under `@ObservationIgnored` | reads the observed values it depends on | a stale cache showed a deleted file (T-183) |
| A note read empty while iCloud writes it | never trusted: read again | a subtask lost its parent (T-236) |
| A note iCloud evicted (dataless: `SF_DATALESS`) | never read on the main thread, nor read at all while evicted: the scan asks iCloud for all of them at once (`startDownloadingUbiquitousItem`) and reads each as it arrives | each read waited for its own download, about 1 s a note: launch took 6 minutes (T-431) |
