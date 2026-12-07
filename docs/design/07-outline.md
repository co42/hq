# 7. The outline: Tasks and Backlog

One AppKit table (`NSTableView`, view-based, flat: each row's depth and fold come from the model in one pass, and a change lands as one diff of row ids) holds the one list; the backlog is a status. Edited like a markdown todo file.

**Each task is a card, each story a block.** A story is a top-level task with subtasks; every top-level task, story or not, has the same two-line header (2026-12-07, Co). A task whose subtasks show is a **block**: a tray (radius 16 at the top level, 12 inside) holding its header, bare, and its subtasks' cards; trays nest. **A tray is painted as a card** (2026-12-04, Co): a card's fill, hairline and shadows, lit and frosted as cards are, so the nesting and the shadows show the depth. A story is one block; folded, its tray alone, its header and progress line on it (2026-12-03, Co). A task with no subtasks open is a card (radius 8, a top-level one 16 as a tray): raised, no edge for a state, flat and quieter once done. **Raised means now**: a backlog card is flat too, a done one's look with its title in primary. Cards and trays are Core Animation layers behind the rows, so a scroll redraws nothing; as a task folds or unfolds, they slide with the rows (0.25 s). Cards reach the section's edges: no lines between tasks.

**A selection fades nothing** (2026-12-04, Co): a selected card takes its ring, every other card stays as it was. What a task is blocked by shows in its chips, what it comes after in its window (§8).

**Indents and spacing**: a subtask's card sits 24 pt in from its parent's at every level, a story's own too. A story's tray has 10 pt of padding around its subtasks, a block's 8. A header sits on its tray's edges and top, its own 12 pt of padding the tray's, so a story's glyph, title and end line up with the other top-level cards' and a block's with its sibling cards' (2026-12-03, Co). 8 pt between cards, top-level ones without subtasks too; 16 pt around a story (2026-12-01, Co).

### Card

**At rest, what tells its story; under the pointer, the rest** (2026-12-07, Co): a card shows its PRs and its chevron at rest; its time, files, pages, Slack messages, description button and a story's filter fade in (0.12 s, on their layers, so a hover redraws nothing) on the card under the pointer, the selected one and the other selected ones, never over a title being edited; hidden, they take no click. The time has its own column, kept, so it shows in place; the links and buttons keep no room (2026-12-07, Co): they sit over the end of the line, before its PRs, and what they cover fades out under them over 16 pt, the row's own fill showing through, frosted, lit or flat as it is (2026-12-07, Leader); a click there takes the button, in the fade the card, never what it covers. The menus and keys still reach everything (§13, §18); its controls show their plate (§12, Hover). A subtask's line is 36 pt, Body 13; a top-level task's header 58 pt (below). 12 pt of padding left and right in every card and header, top-level or not, so every top-level glyph, title and end line up, folded or open (2026-12-03, Co).

```
[face] ◐ T-282  ⏰ cluster-api: place by instance + optional geo region  • tag      (▤ ⊞)  ⑂ #5460 ◌   ⊖ 1   ▬▬ ▬   (2d)  ›
```

- **From its start**: the face (below) · the **status glyph**: a click moves to the next status, as ⌘Return does; ⌥-click opens the status menu (each status with its glyph, the current one checked); it takes clicks over the line's full height · the **key**, always, on its **quiet pill** (2026-12-01, Co): the labels' fill, mono digits in secondary (`KeyLabel`, `KeyField`), as everywhere a task's key shows (cards, PR and file rows, the task window, the pickers, the Archive, Quick Open), plain inside a blocking chip; it deepens under the pointer; a click copies the task's line ("Task T-12: Title", as Copy) and turns it the accent color a moment. It takes the list's longest key's width, so sibling titles share their left edge · a **reminder's mark** when a reminder links the task (§11) · the **title**, a text field: a click selects the card, a double-click edits it in place, caret where it landed, a press that moves drags the card; it truncates first, its whole text in its tooltip; when editing ends, `#word` sets the status or project it names, else becomes a tag; after `#`, the statuses, projects and tags that start so are listed · the **project**, only when it isn't its parent's (a neutral chip, its `package` in the project's color; a click picks None, a project or New Project…) · the **tags** (neutral chips, the tag's color as a dot).
- **The title before the chips**: short of room, the tags hide first, as many as don't fit whole, then the project, before the title cuts below its whole width; its tooltip then adds what hid ("Registry · #perf"). The selected row and a title being edited give the chips their room back, down to the title's 120 pt, so their clicks stay reachable.
- **At its end**, right to left, one set of columns per level so siblings line up (2026-12-07, Co): the fold **chevron** (20 pt, kept on every card, shown open or folded on every task with subtasks, at rest too: 2026-12-07, Co); its **time in its status** (on its pill, below, under the pointer or selected); a subtask's **progress** (52 pt, below), the column kept when a sibling has subtasks; **what's blocked**, only on a task that has some, keeping no column (2026-12-07, Co: a kept one left a hole between a row's PRs and its time): "⊖ 2", how many tasks under it are blocked themselves, and each open task it's **blocked by** (below), the count rightmost; then its **PRs** (below), always shown; then, under the pointer or selected, over the line's end, its other **links**, the **description button** (`text-align-left`: a click shows or hides the description and selects the task; in primary on a soft gray tile, `Ink.onFill`, while it shows) and on a story its **filter button** (2026-11-12, Co). On a short line the PRs shorten and hide; a link or button that would reach the title's start hides; the columns stay.
- **Progress**, on every task with subtasks, at any level (2026-12-07, Co): everything under it, never itself, one part per state, done green, doing in motion's color, blocked red, the rest the track, each as wide as its count but never thinner than its rounded ends, and one gap between two parts, 3 pt on every bar (2026-12-07, Co); a 52 pt bar in a subtask's column, 150 × 6 pt on a header. The bar says it alone: its words are in its tooltip, the states it has: "86 done, 1 doing, 2 to do · 1 in the backlog" (2026-12-07, Co).
- **What's blocked under it**: the open tasks under it that are Blocked or blocked by an open task, not only held, not itself. "⊖ 2", the red ⊖ then the number in Meta, as a task's time, in a subtask's column or on a header's second line (2026-12-07, Co), red only in its mark; its tooltip lists each with its reason or blocker. A click shows "2 Blocked Under T-16", each task with its reason; a pick selects it and brings it into view, its parents unfolded, as the "+2" blockers menu does.
- **Its time in its status**, on every card and header, in every status (2026-12-05, Co: "on every row"), under the pointer or selected, hidden at rest in its kept column (2026-12-07, Co): "12m", "5h", "3d", "2w", on a quiet pill as the key's (2026-12-07, Co): Meta in secondary, its digits monospaced, on the labels' fill, every pill as wide as the longest time ("12mo") so a column of them lines up; from when it moved into its status (PLAN.md §5: every task has a date for it, 2026-12-07, Co), in the app's one short form for an age (`Elapsed`: minutes and hours on its first day, "3d" to 13 days, then "3w" to 8 weeks, "4mo", "1y", as a PR's or a session's). Its tooltip has two lines: "**Doing for 3 days**, since Fri 4 Dec at 10:12" and "Created 9 days ago, Sat 28 Nov"; done reads "Done 2 days ago, on Sat 5 Dec at 22:31"; a task in its status since it was made has one, "Todo for 2 weeks, since it was created, Mon 23 Nov". HQ's clock refreshes a row only when its text changes (2026-12-07, Co).
- **Under a subtask's line**, from the key's left: a Blocked task's reason in secondary after its red ⊖ ("Blocked" when it has none); its description when shown, from the glyph's right.
- **Its subtasks, shown or hidden**: the chevron (`caret-right` while hidden, `caret-down` while they show, at rest too: 2026-12-07, Co) toggles them, its tooltip saying what a click does; ← → and ⌥← ⌥→ (Keys); the card's menu has Hide Subtasks or Show Subtasks. With none to show: its card alone, its progress still shown. A search shows all it finds. Remembered per task.
- **A story's filter** (`funnel-simple`, filled while on), on a story's header only: on, its tree shows only its open tasks that are Blocked (with a reason or not) or doing, and the tasks between them and the story, as the same cards; not one only blocked by another task. Turning it on opens the folded tasks on the way; a selected task it hides gives the selection to the story; a task added, indented, dropped in the story or revealed turns it off, so it shows. In primary on a soft gray tile while on; its tooltip says what shows; the card's menu has Only Blocked and Doing, checked while on. Remembered per story.
- **Face** (22 pt; 32 pt on a header, beside both its lines, as on a session card), in a slot before the status glyph on every card, as on PR, file and artifact rows: the session that matters most (one that needs the user, else one working, else the latest active open one, else the latest ended one, dimmed); the tooltip names them all; an orange or red badge when it needs the user; a click shows its session's menu (§10). Only the task's own sessions, never its subtasks'; a subtask whose session is its parent's shows it too. No session: a plain avatar, a quiet gray tile with a silhouette (`NoSessionFace`); a click offers Start Session… (⌥⌘Return).
- **A top-level task's header**, story or not, open, folded or blocked, is **two lines, 58 pt** (2026-12-07, Co): its 32 pt face and its status glyph centered on it (2026-12-07, Co); on the first line, its key, reminder and title in Title 3 semibold, the title cut before its PRs as on a subtask; its whole end, the PRs, the links and buttons that fade in, the time and the chevron, centered on the header (2026-12-07, Co); on the second, from under its key up to its PRs (2026-12-07, Co): its **progress** (a 150 × 6 pt bar) and the doing glyph with how many are doing ("◐ 7"), "⊖ 2", its own Blocked reason after its red ⊖ (cut first), then its project and tags. Its description shows under it when shown. Its first subtask (⇧N, Add Subtask, a drop) makes it a story, on its tray; its last one deleted, outdented, moved out or hidden makes it a card again, the same height; cards and trays slide to their new size (0.25 s). Measured in the layout probe (`story-T-n`) and the UI check: every header 58 pt.
- **A story's header** has no card of its own: bare on its tray (2026-12-03, Co), so a folded story is its tray alone; a selection's ring takes the tray's top down to its header's foot, all of a folded tray.
- **A block's header** (a subtask with open subtasks of its own), semibold, sits on its tray's edges with no card, so its glyph, key and title line up with its sibling cards'. A tray's padding is on both sides, so a block's chevrons and description buttons sit 8 pt in from its header's, one column per level. A status glyph pops when the user changes it (§12).
- **Selected**: a 2 pt accent ring on the card's own layer, whole, and a faint accent tint, as a session card; gray, without the ring, while the outline doesn't have the keyboard. A double-click outside the title and description, Space or ⌘I opens the task's window.
- **Several selected** (2026-11-20, Co): ⌘-click adds or removes a task, ⇧-click selects the range to it, X adds or removes the focused task (as Linear). The **focus** is the task the arrows move and the one-task keys act on: while several are selected, or once X kept a lone one, the arrows move it and the selection stays. No second ring (2026-11-20, Co): the focused selected card has the selection ring, the other selected cards a thinner, lighter one (1 pt, the accent at 60 %, `Metric.keptRing`, `Ink.keptRing`), each the tint; a focused card that isn't selected has the hover fill (`Ink.hover`), no ring. A plain click or Escape goes back to the focused task alone; Escape again unselects. X on a lone task starts keeping it, so ↓ then X adds the next; X on the last one kept goes back to one task, never none. The focus moves only with ↑ ↓ or a click: it stays put while the tasks change under it, and comes back with the selection when Tab returns to Tasks. A drag from a selected card moves them all, each as its card.
- **No types**: the page, the modal, the menus, `hq` and its skills have none. Older notes keep their `type:`; `#bug` in a title is a tag.
- **Four statuses**: Backlog (later, at any level), Todo, Doing, Done. The glyph's click and ⌘Return go Todo, Doing, Done, Todo; a backlog task's to Todo. What the user must check is a ping (§11) and the task stays doing; nothing on a row asks for the user.

### Blocked, blocked by, after

The tree is the plan: a task needs its subtasks. Three things more, stored in the task's note (PLAN.md §5):

- **Blocked**: it can't be done now, until the user or a session unblocks it. A reason is optional. The glyph stays the status; the reason shows under a subtask's title or on a header's second line, quiet after its red mark: red stays in the mark alone.
- **Blocked by a task**: it can't go on until that task is done, then lets go on its own. No reason. A quiet capsule per open blocking task at the card's end, its ⊖ red, "⊘ T-268" (three, then "+2"), its title in the tooltip: a click selects that task and brings it into view, unfolding its parents ("+2": a menu of the others). No line.
- **After a task**: the order the user means. The list shows it nowhere; the window lists both (§8).
- **Nothing moves on its own**: neither link changes the order, which the user sets (a drag, ⇧↑ ⇧↓) or a session, through `hq`.
- Worked out, never stored: **ready** (todo, not blocked, nothing it comes after still open), the progress line's counts, a done task holding nothing.
- **A Blocked task holds what's under it**: its open subtasks that aren't doing are held, not ready, and count as blocked on the progress line. Their rows don't change: the glyph or the chips stay on the task that holds them.
- **Setting them**: Block… (B) asks for an optional reason, Unblock (B again) clears it. A reason is one line, as a title, a project and a tag name are: ⌥Return puts no break in it anywhere, and a break pasted or sent through `hq` becomes a space. Edit Reason… changes a Blocked task's reason (its popover, filled in, Save; in the task's window, the keyboard goes to the reason). Blocked By… (⇧B) and After… (A) pick a task in a popover under the title ("Search a task, or type its key"; the story's open tasks first, for After the one above first; a link that would go in a circle, or that the tree already says, isn't offered). The row's menu and Task in the menu bar have them, with "Not Blocked by T-n" and "Not After T-n". And a task dropped on another (§7, Drag and drop).

### Keys

Keyboard first, as in an outliner: the rows take arrows and single keys; a title or a description takes text until Escape gives the keyboard back to the rows. On the page, Tab and ⇧Tab move the keyboard from section to section in the page's order (§4: Sessions, Pull Requests, Tasks, Files and Artifacts by default), round the page, skipping empty ones; the section left unselects and gets its selection back when Tab returns; the page scrolls the selected row or card into view (the arrows too); in each, the arrows move the selection and Return or Space opens it (Return opens a session in Ghostty). In a title or a description, Tab goes between them.

The keys act on every selected task, but Return, Space, ⌘I, ⌥⌘Return and ⇧N act on the focused one, and B, ⇧B and A do nothing on several (its menu has no Links ▸):

| Key | Does |
|---|---|
| ↓ ↑ | next / previous task; ↓ on a task window's last subtask types in its new subtask's card; with several selected, they move the focus |
| X | add the focused task to the selection, or take it out |
| ⌘-click, ⇧-click | add or remove a task / select the range to it |
| Tab ⇧Tab | next / previous section |
| ← | hide its subtasks; on a task that shows none or has none, select its parent |
| → | show its subtasks; on one that shows them, select its first subtask |
| ⌥← ⌥→ | hide or show the subtasks of it and every task under it |
| Return, or a double-click on the title | edit the title |
| ⇧Return | show / hide the description |
| N / ⇧N | new task below / new subtask, title edited, in the project in effect there (its own or a parent's), written on it; N with no task selected opens New Task… |
| ⇧→ / ⇧← | indent under the sibling shown above / outdent; a held key does nothing more |
| ⇧↑ / ⇧↓ | move past the sibling shown above or below; past the first or last, out one level, above or below the parent; a held key stops at the first or last. Siblings the toggles or a search hide are stepped over, so every press moves the row on screen |
| ⌘Return | next status (Todo, Doing, Done, Todo…) |
| B / ⇧B / A | Block… (or Unblock) / Blocked By… / After… |
| Escape | among several, back to the focused task; else unselect; in a task's window with nothing selected, close it (an edit there ends first, its text kept) |
| Space, ⌘I, a double-click | open the task's window |
| ⇧⌘B | move to the backlog / out of it, to todo, at any level; nothing moves (in a task's window, the selected subtask) |
| ⌥⌘Return | Start Session… |
| ⌫, ⌘⌫ | delete (Undo) |

In a title:

| Key | Does |
|---|---|
| Return | new task below (first child when the task is open with children), in the project in effect there; nothing on an empty title |
| Tab, ⇧Return | edit the description (shown, even when empty) |
| ⇧Tab | edit the previous task's title |
| Escape, ↑ ↓ | end editing; the row (or the one above or below) is selected |
| ⌘Return, ⌘I, ⇧⌘B, ⌥⌘Return, ⌘⌫ | as on a row |
| ⌫ at the start | nothing: the caret stays, the task stays |
| ⇧← at the start / ⇧→ at the end | outdent / indent, the title still edited; a held key selecting the title stops at its edge |

In a description: Escape and ⌘Return save and select the row; Tab saves and edits the next task's title, ⇧Tab this task's title.

**Focus never drops.** Escape ends an edit and keeps it (⌘Z undoes). A task left with no title, description, subtasks or outputs is deleted (Undo). A selected task that leaves the list (deleted, or hidden by a toggle or a search) gives the selection to the task above, else below; a task marked done or moved to the backlog while that toggle is off leaves at once, and ⌘Z brings it back where it was, selected. Folding a task whose subtask is selected selects the task; dropped rows stay selected; rows that move keep the selection and the keyboard. Every edit is one Undo step named after it ("Undo Indent", "Undo Move to Backlog"). The rows' keys come before the menu bar's, so they never depend on its state.

### Description

Markdown, rendered (§9) inside the task's card under its first line. Shown one task at a time, no toggle for all: the card's description button, ⇧Return or Show Description in its menu (even when empty, to write one). A double-click or Tab from the title turns it into the markdown editor in place, the caret on the source under a double-click: the editor takes the rendered text's exact place and size, an accent outline 4 pt around it as in the task's window, and grows with its text up to 480 pt, then scrolls (the row doesn't move). A click selects the row and still reaches links, checkboxes and chips; the outline's descriptions aren't selectable text. Escape or ⌘Return saves. The outline shows its first whole blocks up to its 20th line, then "N more lines: open the task to read them all."; when the block that crosses the 20th line is the first one, a table shows its first rows, code its first lines, a list its first whole items, a diagram all of it. The modal shows it all. An empty description hides when editing ends. No comments: a task has a description only.

### Links on a card

At a card's end, in one family: same size, same weight, secondary; only a merged PR colors its icon, violet.

- **A PR**: its state's icon, its number, and where it stands as one glyph, no words (2026-12-02, Co: one glyph, CI first; `PRMark`, the same on a card, a task's window, its chips and the Link… picker): its checks while they run (the ring in motion's color, still on a card; Pull Requests rows keep theirs turning) or failed (the red x disc alone); once they passed, or with none, its review as a seal: gray `seal-question` waiting for a review, orange when it waits for the user's (approved by someone else or not), green `seal-check-fill` approved, red `seal-warning-fill` changes requested; a gray dashed circle a draft; merged and closed say it with their icon. Its tooltip, under the PR's title, gives the checks ("Checks failed: 3 of 12", each failing job) then the review ("Approved by noor", "Changes requested by theo"), as a PR row's pill and checks glyph (§6); the task's window says it in words ("PR · Approved · 2 hours ago"). **An issue**: its icon and number. A PR or issue HQ hasn't fetched yet shows its kind's icon, gray, and reads `owner/repo#n` (its number on a card), wherever a link shows. Two of them, then "+3". On a short line the symbols go first, then the links.
- **Files, artifacts, Slack messages and web pages**: an icon each (`file-text`, `globe-simple`, `slack-logo`, `link-simple`), with a count when several ("▤ 2").
- **A click** opens the link; several of a kind, "+N" and "+1" always show a pick menu (2026-12-01, Co), as a right-click does (§4); the tooltip names them all. A pick opens what a chip's click opens, in HQ: a PR's or an issue's window, a file's, an artifact's (a web page and a Slack message open outside). A PR or issue HQ hasn't read from GitHub yet opens its window all the same, never the browser: its page, "Asking GitHub about it…" where its state line goes, Reload, Copy and Open on GitHub, and HQ asks GitHub at once.
- **Read at a glance**: a tooltip wraps at 64 characters, one link's whole text at most 8 lines; several links, a line each, cut at a word with "…" (a web address in the middle). Pick menu items, the blocking tasks' "+2" menu, a link chip's tooltip anywhere and a link's row in the task's window are cut the same, the whole title in the item's tooltip.
- **The same at rest and selected**: every kind draws the same tokens whether the card is selected or under the pointer; at rest only the PRs show (above); only a short line hides them.
- **A PR shows on the task it's linked to**, by the session that works on it or the user (`hq task link`, a drop): HQ never links a session's PRs to its tasks on its own.
- **Linked tasks** (`hq task link T-12 T-34`, or T-34 dropped on T-12 and Link to) aren't drawn on the card: T-12's window lists them.

### New Task…

**New Task…** (⌘N, ⌥⌘N New Backlog Task…, the + in the Tasks header, + › New Task…, N with no task selected, the menu bar and Dock menus) opens a sheet of its own (560 × 368 pt), laid out as New Reminder… (§11): **Task** (the title, with the keyboard; `#tags` and the `#` list work as in a title in the list: 2026-11-24, Co), **Description** (optional, the markdown editor, four lines then it scrolls), **Status** (segmented: Todo, Backlog; ⌥⌘N picks Backlog), **Project** (a pop-up: None, then every project), **Links** (below), then Cancel and **Add Task** (Return in the title, or ⌘Return). The task goes first in the list (2026-11-24, Co), one Undo; the sheet goes, Tasks unfolds and its row is selected (a backlog task while the backlog is hidden rolls the toggle's count).

**Links**, in New Task… and New Reminder… alike: the chips of what it will link, each with ×, then **Link…** (the popover a task's has, §8). A Slack link on the clipboard comes on its own, as Things' Quick Entry with Autofill: a short chip, and the title takes the message's first line until the user types their own. It comes to every new sheet while it's on the clipboard; × drops that copy for good. A Slack link pasted into the title becomes a link, out of the words.

### Search and filters

The list's header has its search field ("Search Tasks"; Escape clears it). A search shows the tasks whose title, key, project or #tags have every word, whatever their status, hidden backlog and done ones too, and their parents, nothing else (not a match's siblings or subtasks). The toolbar's search does the same. "3 of 14" in the header while one runs. No filters: the toggles do status, the search a project or a tag.

### Done

A done task stays where it is, checked; the Done toggle off hides it at every level, unless an open task is under it. A status change never moves a card.

### Backlog

A **status**, at any level: a story for later, or a step pushed to later. The Backlog toggle off hides a backlog task with everything under it; on, they show where they sit, flat. ⇧⌘B moves the selected tasks to the backlog, or out of it to todo; a task turning doing takes the backlog tasks above it to todo. A backlog task and what's under it are never ready (`hq` says "later: T-n is in the backlog"); an active task's progress counts them apart, "2 in the backlog" in its tooltip; a task in the backlog itself, or under one, counts them as to do (2026-12-07, Co).

### Archive

Stories leave the list for the **Archive** only by hand. **Archive All Done…** (the Task menu; the Tasks header's Archive menu, under Show Archive) takes every story done throughout, after an alert that names how many ("Archive 4 done stories?", Archive 4 Stories, Cancel; with none, "No Done Story to Archive"), one Undo step for all. **Archive** (⌃⌘A, Mail's key; the Task menu, the card's menu, the task window's More) takes any top-level task in any status, one Undo step that puts it back in place. HQ takes ⌃⌘A before the menus, by its letter: with nothing to archive it does nothing, never Go › Archive (⇧⌘A). It leaves at once, the task above takes the selection. A subtask goes with its story only. The Archive window searches and brings stories back (§8).

### Order

The user's, by drag or keys: one order for the list. A new top-level task goes first, whatever its status: New Task…, `hq task add`, Unarchive (2026-11-24, Co); a subtask goes last under its parent; N and Return on a row add right below it. Claude makes a backlog one only when the user asks for the Backlog (`--status backlog`). A drop between two cards with hidden ones between them lands right before the card under the line.

### Drag and drop

The most important interaction. It must feel buttery smooth.

- **The whole card drags**: a press that moves anywhere on a card, its title included (not a title being edited, its glyph, face, chevron or links), drags the task: between cards it moves there; on a task's card the drop menu asks (below); on a session's card or an open team's row it links to that session (§5); in another app (Ghostty) it types the task's line. The drag image is the card alone, without the gap and tray around it.
- **A line for other apps**: every item dragged out of HQ, and Copy (§13), gives one line per item, its kind, key and title, what a session can act on: "Task T-12: Retry budget for blob uploads", "PR acme/registry#418: Retry budget", "Issue acme/registry#77: Flaky push", "Session <id>: registry: retry budget", `File "2026-11-09 - Jobs network"` (the name `hq file show` takes), "Artifact <address>: HQ Notification Center", "Slack <address>: Noor in #registry: …", "Link <address>".
- **Where it lands shows before release; the cards hold still**: over the middle of a card, that card takes a 2 pt accent ring and a touch of the accent; over its top or bottom quarter (8 pt at most) or the gap between cards, an accent line with a ring at its start shows where it goes, at the left of a card of that level. On the list's header, the item goes to its end. The page scrolls near its edges.
- **It lands where it's let go**: a moved card takes its place at once; nothing slides back from where it came from.
- **Tasks dropped on a task ask**: a menu opens where they landed: Add as Subtask(s) of T-n, Add Above T-n, Add Below T-n, then Link to T-n, T-n Is Blocked by …, … Blocked by T-n, T-n Comes After …, … After T-n; what can't be (into its own subtree, a circle) is dimmed. Escape leaves everything as it was. PRs, files and artifacts dropped with them link at once.
- Never into its own subtree: the outline refuses it and the cursor says so.
- A cancelled drag (Escape, or a drop outside the window) leaves nothing behind. The rows hold still until AppKit ends the drag, also after a drop elsewhere in the window and while a refused drag's image slides back: AppKit closes its drop gap on the rows it had. A drag whose end never comes lets them go 3 s after the button is up.
- Every drop is one Undo step. Option copies nothing: tasks are unique, the cursor shows a move only.
- **Linking by drag**: a file, an artifact or a PR (its row in Files and Artifacts or Pull Requests) dropped on a task's card links it to that task: the card under the pointer highlights, the link shows on it, one Undo; one already linked there is refused. A task's row or chip dropped on a session's card or an open team's row links it too. Other apps get its line.

Its decisions, dated: [DESIGN-HISTORY.md, §7](../DESIGN-HISTORY.md).
