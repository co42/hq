# hq — design history

What HQ's design removed, and the names that went with it. How HQ is now: [DESIGN.md](../DESIGN.md).

## 19. Gone

What HQ had and the user removed, so it doesn't come back by accident. The names it had are in Retired names, below.

| Gone | Task | Why |
|---|---|---|
| Folders, the sidebar, the inspector, the view picker, the board | T-46 | one page, everything else in a sheet |
| Comments on tasks | T-42 | too noisy: one current description |
| The Edit button on a description | 2026-11-05 | a double-click edits |
| Several faces on one row | T-213 | one face, the session that matters most |
| Task types on the page and in its menus | T-218 | not used (older notes keep `type:`) |
| Task types in `hq` and its skills (`--type`) | T-220 | not used: sessions set a project, no type |
| Hide on an open session | T-262 | every open session is on the grid |
| Hide Done in the Backlog | T-178 | its Status filter does it |
| Open on GitHub on PR rows | T-191 | in the row's menu and the modal |
| The question on a session card | T-196 | in its tooltip, modal and terminal |
| The task's title on file and artifact rows | T-195 | the date sits on the right instead; the maker is in the tooltip |
| Text under "All reviewed" and "All caught up" | T-172, T-308 | the seal and the title say it |
| "Today" in the toolbar | T-204 | the page's day says it |
| The split arrow on + | T-201 | a menu with no arrow |
| The Review status, Review Next, Mark All Seen, the blue "new" dots and glow | T-294 | events are read once in the notification center; the page shows state (a PR's new comments came back on its row in T-893, written words only) |
| GitHub's Updates: approvals, reviews, comments, mentions and failed checks as notification rows | T-893 | 95 of 150 rows were approvals and 43 failed checks the row already showed; what people write is counted on the PR's row |
| The notification center: its sheet, Needs You, Updates, Later and Earlier, its cards, the bell, Go › Notifications, ⌘J for it, the Dock's and the menu bar's Notifications | T-893 | Co read 111 of 139 pings in the terminal and 3 in the center; each thing that waits now shows on what it's about, reminders in the toolbar's Reminders |
| Plain `hq notify` (Updates) and HQ's own update rows (a newer Claude Code, a task that was in Review) | T-893 | updates were cleared unread; news goes in the task's Status, HQ's own in a card, a tooltip or a banner | <!-- docs: ok names a gone command -->
| Later on a review request, the notifications `hq ls` listed | T-893 | Remind Me… on the PR puts it away until then; `hq ls reminders` |
| Mark All Read | T-310 | each notification is read, done or put Later on its own |
| The unread dot on notification rows | T-320 | it repeated the bold name, the section and the tile |
| The done rule: a done task moving to the Backlog the next morning | T-345 | nothing moves unless the user or a session moves it |
| A folded task's face counting its subtasks' sessions | T-346 | opening a task changed its face; a row shows its own sessions |
| Attaching a background session in a new Ghostty tab (`claude attach`) | T-327 | it didn't work the way the user wants: Focus brings forward a tab that shows it, or says it runs in the background |
| The grip, and carrying a task from the rest of its row to link it | T-348, then T-372 (2026-11-10) | the whole card drags: it moves, a drop on a task asks (Link to among the choices), its line in another app |
| Copy Key and Title ("T-12 Title") | T-358 | Copy gives every item's line: its kind, key and title |
| A notification row keeping its place, read or done, until the center closes | T-365 | the user wants each row in its section at once |
| One card behind each list's rows; subtasks indented 20 pt a level | T-372 | each task is a card and each story a block; a subtask 24 pt in from its parent (2026-11-10) |
| A task dropped on a task's row: its last subtask (by the grip) or linked (carried), at once | T-391 | a menu asks: subtasks, above, below, or which link |
| Buttons under the pointer on a row: + Add Subtask, Remind Me…, Move to Backlog, Delete, the dashed face square, the quiet project box | T-372 (2026-11-10) | a card reads the same under the pointer; the menu and keys have them all |
| The description toggle (`text.alignleft`) after a title | T-372 (2026-11-10) | the description button in the card's corner, beside the chevron (fourth preview); ⇧Return, Show Description in the menu, the list's Descriptions |
| The disclosure triangle on a row's left; the key only under the pointer | T-372 (2026-11-10) | a chevron at the card's top right; the key always, after the glyph |
| A line of link chips under a task's title, whole titles on hover; linked tasks among them | T-372 (2026-11-10) | links at the end of the card's first line, one icon family, a PR's status; linked tasks in the task's window |
| The progress ring on a task with subtasks | T-372 (2026-11-10) | a block's small bar with "2 blocked" and "1/3"; a story's progress line |
| A session's PRs shown on every task the session is on | T-393 (2026-11-10) | a PR shows on the task it's linked to; sessions link it there |
| The lines between tasks: "blocked by" in a gutter on the right, "after" arrows on selection | T-372 (2026-11-10, after the second preview) | a chip per blocking task; the selection lit what was related until T-1147; the task's window lists them; cards reach the section's edges |
| The yellow edge of a doing card; the Blocked and blocked-by glyphs over the status | T-372 (2026-11-10) | too loud: the glyph is always the status, the red edge and the chips say what holds it |
| Quick Look on a task (Space: its description in a popover) | T-372 (2026-11-10, fourth preview) | unclear what it showed: Space opens the task's window again; the description button and ⇧Return show a description |
| Selecting several tasks (⇧-click, ⌘-click) and moving them together | T-391 (2026-11-10, fourth preview) | moving several crashed: one task at a time. Back on 2026-11-20 (T-568): the cause fixed in v13.1 (`isFlipped` read off the main thread as the drag drew the cards), `tools/lint.pl code` holds it; a UI check starts a drag of two cards through AppKit's own tracking |
| One fold that hid every subtask (AppKit's disclosure); a folded row opening under a drag | T-372 (2026-11-10) | three modes on the card's own chevron: all, only blocking and doing, none |
| The face at a card's end; nothing for a task with no session | T-372 (2026-11-10, third preview) | a slot at the line's start on every card, as on PR rows; a plain avatar when no session is on it |
| A big card's description line | T-372 (2026-11-10, third preview) | its title and progress only; its description button and ⇧Return show the description |
| Cards parting under a drag (gap feedback) | T-372 (2026-11-10, third preview) | the cards hold still: a line where it lands, a ring on the card it drops onto |
| The accent bar between session cards; Make Root or Cancel asked when a team's session was dropped between cards | T-437 (2026-11-11) | sessions drag as tasks do: a line with a ring where it lands, and it lands there |
| A session card growing under the pointer | T-438 (2026-11-11) | it cut the ring off a dragged card's sides; hover lifts it with a deeper shadow only |
| Only Blocking and Doing: the subtasks blocking another and the first five doing ones, Blocked ones left out | T-442 (2026-11-11) | Only Blocked and Doing: every Blocked, blocked-by or doing subtask and the tasks on the way, nothing else |
| Three modes on a task's chevron (all, only blocked and doing, none; `chevron.compact.down`), its steps on ← → and its Show Subtasks submenu | T-442 (2026-11-12) | the user's filter didn't work as expected: the chevron shows or hides; a story's filter button keeps its Blocked and doing tasks |
| One column of chevrons down a story: nested trays sharing the story tray's right edge (P-2 B) | T-445 (2026-11-11) | a block's subtasks had no margin on their right: a tray's padding on both sides, one column per level |
| A monospaced markdown editor in a fixed 160 pt box | T-368 | the editor looks like the rendered text, so switching moves nothing; it grows with its text; code stays mono |
| A description's editing box and hint line in the task's window; a note's editor over its whole page | T-368 | switching moved the text and hid the note's byline: only the text turns into the editor |
| A note's text on the bare canvas, 760 pt wide, its title in Title 2 | T-470 | it read as a screen of the app, not a document, with lines too long to read: it's on a card, 600 pt of text, the title in Title 1 |
| The outline's description editor in a filled, framed box; a role's text on the bare canvas; New Task's description as a plain field | T-469 item 8 | each place showed and edited markdown its own way: one part, the accent outline while editing, the cards, the editor in forms |
| Every other card fading to 35% on any selection, its surface too, also with HQ in the back | T-422 (2026-11-11) | only the content of cards unrelated to a selected task's blocked-by and after links fades, to 62%; nothing while the window isn't key |
| "N ready" and its accent mark on a story's progress line | T-422 (2026-11-11) | ready is the rest: done, doing and blocked say it; its mark was the loudest on every story |
| The task window's properties card (Status segmented, Project, Tags, "Blocked: No" and Block…), its relation card's "+ Blocked By…" rows, the description's Edit column, Link… under its card | T-422 (2026-11-11) | the status glyph at the title's left, one chips line, a Blocked line only when blocked, each group's action on its label line |
| Fork Session (the Session menu, a session's menu, the session's header) | T-408 (2026-11-11) | Start Session from Its History…: the same conversation so far, through Start a Session, so the new one still gets its own role, parent, task and first message |
| Session cards in 3 and 4 columns; the time beside the name and the state beside `repo · branch` | T-409 (2026-11-11) | every card the same size, two columns from 1060 pt: room for a team's faces; the time over the state on each card's right edge, lined up down the grid. Columns came back with T-901 (2026-12-01, Co): as many as cards of 340 pt fit, the name, time and state on line one, the team's faces after the pills on line two |
| A subtask's blank face slot when its session was its parent's | T-452 (2026-11-13) | every card shows its face: a blank slot read as no session |
| The Backlog section, its disclosure and its filters (Status, Project, Tag); Hide Done; the per-list searches and Descriptions; "On the overview" and "In the Backlog" in a task's window; New Task…'s In; new backlog tasks at the top of the Backlog | T-471 (2026-11-16) | one list: backlog is a status, the Backlog and Done toggles show those tasks where they sit, off at rest; the search finds a project or a tag |
| The board migration (status columns to the two lists, 2026-11-04) | T-471 (2026-11-16) | every note had moved long since, and v16's notes have no `list`: it took them for board notes |
| Done stories going to the Archive on their own, and Settings › General's "Archive done stories after" | T-537 (2026-11-16) | nothing moves on its own: Archive All Done… takes them when the user says so, after naming how many |
| The Descriptions toggle in the Tasks header and View › Show Descriptions in Tasks | T-538 (2026-11-16) | not used: a description shows one by one, with its card's button, ⇧Return or Show Description, also on several selected rows |
| Mark Reviewed (menus, the PR window, Go) | T-540 | Dismiss takes a review out of Needs You; Next Review only moves on |
| Show Details, Randomize Face, Mark Done and Move to Backlog in context menus; Copy Text | T-540 | Open is the first item; the face is a button in the session window; Status ▸ sets the status; Copy |
| Copy Link, Delete, Open in Obsidian, Close Session and the model menu as header buttons | T-540, T-569 | in ⋯, the item's menu |
| The pointing hand over buttons, menus, icons, faces, chips and checkboxes (`clickable()`, `handCursors()`, `trackHandCursor`, `HandTrackingView`) | T-601 (2026-11-18) | macOS keeps the arrow over controls: the hand over a link in text only; added by hand, it went missing every release |
| A color per section tile (Pull Requests purple, Sessions the accent, Tasks indigo, Files and Artifacts teal), the section bar's symbol in its color | T-906 (2026-12-01, Co) | one quiet gray tile for every section, its symbol in secondary: color stays for state (§4) |
| The focused card's second accent ring, 3 pt outside its selection ring, among several selected | T-708 (2026-11-20, Co) | two highlights on one card: the focus keeps the selection ring, the other selected cards a thinner one, an unselected focus the hover fill |
| An empty section's card: the PR card's green seal and "Nothing to do" (`AllClear` on the page), "No Sessions" with New Session…, the outline's "Nothing open" row, empty Files and Artifacts cards side by side | T-902 (2026-12-01, Co) | the header alone with a quiet line after its count and a link where one helps (`SectionNote`, §4) |
| The list's New Task card under its last task (Quick add, the quick-add line: Return kept it for the next, ⌥Return made a backlog task, a Slack link pasted in it became the link) | T-772 (2026-11-24, Co) | a new task goes first: the + in the Tasks header and N open New Task…, which takes `#tags`, a backlog status and a Slack link |
| A PR or an issue HQ hadn't read from GitHub yet opening in the browser, and a card's "+1" opening its PR straight away | T-888 (2026-12-01, Co) | its window opens in HQ all the same; "+N" always shows its menu (§7) |
| Related tasks' Blocked by section and its Block… and Blocked By… on the label line, in a task's window; the Blocked line under its labels with Unblock | T-760 (2026-11-24, Co) | what blocks a task is one row under its labels: the reason edited in place, ×, a chip per blocking task, Block… and Blocked By… |
| A task card's quiet fill under the pointer | T-637 (2026-11-20, Co) | only the control under the pointer lights up, with its plate; a card stays the same (§7) |
| The kind tile on the Files and Artifacts cards' rows (teal for a file, indigo for an artifact) | T-907 (2026-12-01, Co) | each card holds one kind: the maker's face, then the title; mixed lists keep the tile (§6) |
| Glass background: the page and sheets on Liquid Glass over what's behind the window, a switch and a strength in Settings › Appearance (and before it, v16's glass canvas, T-522) | T-642 (2026-11-24, Co) | removed after trying it: the page stays on its gray canvas with the sky |
| Settings › Projects' section per project with one Folder (Choose…) and a comma-separated GitHub field; "Folder and GitHub…" on a project chip | T-863 (2026-12-01) | a list of projects beside the selected one: several folders and repositories, rename, delete; Edit Project… on the chip |
| The Reviews and Yours cards side by side, each with its filter (Reviews: Not Approved, Waiting for You, All; Yours: Not Dismissed, All), View › Reviews, Show Drafts in Reviews and Yours; the status as two lines of words | T-868 (2026-12-01, Co) | one inbox grouped by what to do (Review, Fix, Merge, Waiting on others, Drafts), one filter (Active, All), a state pill and a checks glyph |
| SF Symbols, and the drawn PR glyph (`PullRequestArt`) | T-869 (2026-12-01, Co) | every icon is Phosphor's, bold, fill for discs and on states (§12, Icons); the Refresh arrow no longer turns while HQ asks, it dims |
| The snail, among the animal faces | T-903 (2026-12-01, Co) | too small to read at 16 pt even redrawn; the skunk took its place in the draw |
| A reminder's Important: New Reminder…'s checkbox, ⌘Return in the popover's field, the editor's flag, `hq remind --important` (gone 2026-12-04, T-1073), the orange button and tile only for an important one | T-921 (2026-12-02, Co) | every reminder is alike: each due one gives a banner (Done, In 1 Hour) and counts on Reminders, orange while one is due | <!-- docs: ok names a gone flag -->
| "3 of 7" on the Projects button, and New, Projects and Reminders sharing one glass | T-927 (2026-12-02, Co) | the shared glass moved the icons as the label grew; each has its own glass, and the button reads "6" in a small accent capsule |
| A session's time in its own column beside its state capsule, on cards and team rows; "Asks a question" and "Wants permission" in the capsule | T-964 (2026-12-02, Co) | one capsule says both, "Asks · 11m", as the session's window drew it: the name gets the width; the sentence is in the capsule's tooltip |
| A story's title on a line under its key, and its progress line while it's open | T-962 (2026-12-02, Co) | one line, title first, 46 pt; the progress line only folded or filtered, the glyph's tooltip says it open |
| The PR inbox's title line: "To do" with what each group holds ("1 reply · 3 to review · 7 to fix…"), and its filter pop-up (Active, All, Show Drafts); the PR glyph on the drafts line; Waiting for review merged into Waiting on others under All | T-961 (2026-12-02, Co) | counts said twice, and one control for one hidden group: waiting on others folds into the card's foot line as drafts do; View › Pull Requests keeps Active, All and Show Drafts (§6) |
| The day's line under the date ("4 sessions need you · 2 reviews wait · 3 working · 8 tasks open", "A quiet day…"), and the date in Large Title | T-963 (2026-12-02, Co) | it repeated who waits, the Review group and Tasks' count and couldn't be clicked; what waits is counted on the section bar, the date is Title 1 |
| The page's date over the first section ("Wednesday 2 December") | T-973 (2026-12-02, Co: "useless") | the system's clock says the day; the first section starts under the toolbar |
| Answers in a session's window: its needs-you box's buttons that typed one key at the dialog in Ghostty | T-975 (2026-12-02, Co: "half baked") | typed keys depend on the dialog's layout, its timing and the terminal's focus; answers go in the terminal until a hook answers as data (T-976) |
| A story's own card, inside its tray: folded, a card in a card | T-991 (2026-12-03, Co) | a story is drawn as a block: its header bare on its tray, its subtasks indented inside; folded, the tray alone |
| The status hues as label colors: red, orange, yellow and green for tags, projects and roles | T-1005 (2026-12-03, Co) | they read as failed, waits on you, marked and done; a name that had one takes the nearest label hue (red pink, orange and yellow brown, green mint) |
| Colored kind tiles and link icons: an open PR or issue green, a closed one red, a draft gray, files teal, artifacts indigo | T-1005 (2026-12-03, Co) | an open PR is the normal state of the whole list and needs no color; kinds aren't states: merged keeps its violet, the rest are quiet |
| Blocked in red beyond its mark: a Blocked card's red edge, its reason's words in red, the blocked-by chips red | T-1005 (2026-12-03, Co) | waiting on someone is calm, not broken: a wall of red for something that needs nothing now; the red ⊖ mark alone says it |
| Doing in yellow; Apple's system colors as HQ's palette; violet in the warm sky | T-1005 (2026-12-03, Co) | one hue, one meaning: doing is work in motion, on the accent; yellow only marks text; HQ's own palette (Slate) weighs its roles the same; violet is merged's |
| Controls that are on in the accent: section toggles tinted blue, the Projects count on an accent capsule, a story's and a card's toggles on an accent tile, an open team, the pin | T-1005 (2026-12-03, Co: "I like grey better, we still see it's on") | on is gray, as macOS draws the accent in a background window: the accent stays for selection, links, work in motion and a window's main button |
| The CLI's old names, which ran the new command or said what replaced it: `hq notify --important`, `hq notification done` and `delete`, `hq link`, `hq show`, `hq task ls`, `list` and `note`, `hq tag`, `hq remind --important`, and the flags `--type`, `--now`, `--reason`, `--overview`, `task add --backlog`, `task move --list` | T-1073 (2026-12-04) | 0 uses in 4,600 calls: an unknown command or flag is refused with `hq help` | <!-- docs: ok names the gone commands -->
| Settings › Keys' "In the notifications" section (Next, Open, E for read, L for later, Copy, Delete) | T-1067 (2026-12-04, Co) | the notification center went in T-893; nothing handled E and L |
| VoiceOver code: labels, elements, traits, roles, values, custom actions and announcements on every view, a team card read as one button | T-1081 (2026-12-04, Co) | its two users don't use VoiceOver; tooltips stay, and `tools/lint.pl` keeps the code out |
| The task list's trays as a shade: a story's 3.5% over the page, a block's inside it 3.5% more, lighter than the cards on it in dark mode | T-1147 (2026-12-04, Co: "we see the depth via the outline and the shadow") | a tray is painted as a card: the list has the same two colors as every other section |
| A selection fading the cards it isn't linked to: the content of every card but the selected task's tree, what blocks it and what it comes after, to 62% | T-1147 (2026-12-04, Co) | nothing fades: the blocked-by chips and the task's window say what a task waits on |
| The PR window's Link menu: Link to Task ▸, every open task in one unsearchable menu, and Link to Session ▸ | T-1150 (2026-12-04, plan answer 8) | Link… opens the searchable task finder, as in every item window; Link to Session ▸ is in the PR's ⋯ and right-click menu |
| A task this session isn't on refused (exit code 5) unless `--not-mine`, and a reminder it didn't set the same; the flag is accepted and dropped for one release (v22), then refused as unknown | T-1169 (2026-12-05, Co: 22 refusals in 11 sessions came from Leaders changing their Workers' tasks) | any session changes any task or reminder: one it isn't on runs, with a note naming who works on it and what to do |

**Retired names**: words the docs, the skills and `hq help` no longer use, each with what took its place. `tools/docs-lint.sh` reads this table and fails on any of them outside this section.

| Name | Now |
|---|---|
| `Review Next` | Next Review |
| `Mark All Seen` | nothing: a PR row counts its new comments (T-893) |
| `Show Reviewed` | the Reviews filter |
| `Unfiled` | projects |
| `hq ls folders` | hq ls projects |
| `blue dot` | nothing: v9 removed them |
| `second accent ring` | nothing: the focus has the hover fill (T-708) |
| `--reason` | hq ping |
| `Open in Ghostty` | Focus |
| `red edge` | nothing: the red glyph of a Blocked task says it (T-1005) |
| `red chip` | a quiet chip: blocked-by chips are neutral (T-1005) |
| `trayFrosted` | nothing: a tray is painted as a card (T-1147) |
| `dimmedOpacity` | nothing: a selection fades nothing (T-1147) |
| `Answered from HQ` | nothing: answers go in the terminal (T-975) |
| `Folder and GitHub…` | Edit Project… |
| `Not Dismissed` | Active (the inbox) |
| `Show Drafts in Reviews` | Show Drafts |
| `Waiting for You` | the Review group |
| `big card` | a story's header, bare on its tray (T-991) |
| `day line` | the counts on the section bar (T-963) |
| `A quiet day` | nothing: the section bar shows what waits (T-963) |
| `Glass background` | nothing: removed after trying it (T-642) |
| `Start in Ghostty` | Start |
| `Hidden and Closed` | Closed Sessions |
| `Mark All Read` | nothing: there is no notification center (T-893) |
| `the next morning` | nothing: no task moves on its own (T-345) |
| `Done rule` | nothing: no task moves on its own (T-345) |
| `claude attach` | nothing: HQ never attaches a background session (T-327) |
| `--type` | nothing: tasks have no type (T-220) |
| `Copy Key and Title` | Copy: the kind, key and title of an item (T-358) |
| `Read in place` | a row moves at once (T-365) |
| `its grip moves` | a drag from anywhere on the card (T-372) |
| `progress ring` | a block's small bar, a story's progress line (T-372) |
| `Quick Look` | Space opens the task; its description button shows a description (T-372) |
| `hq-tasks` | the hq skill: plugin 0.10.0 merged them |
| `under the task's row` | on the task's card (v13) |
| `Exit code 4` | nothing: hq opens HQ, sessions never met it |
| `in New and Reminders' glass` | each on its own glass (T-927) |
| `notification center` | who waits, the Reminders popover, a PR's new comments (T-893) |
| `Needs You` | who waits (T-893) |
| `Go › Notifications` | Go › Reminders (T-893) |
| `hq ls notifications` | hq ls reminders (T-893) |
| `hq notify "` | hq ping (T-893) |
| `In the notifications` | nothing: Settings › Keys lists no notification keys (T-1067) |
| `hq notify --important` | hq ping (T-1073) |
| `hq notification done` | hq reminder done (T-1073) |
| `hq notification delete` | hq reminder delete (T-1073) |
| `hq link ` | hq task link (T-1073) |
| `hq task ls` | hq ls tasks (T-1073) |
| `hq task list` | hq ls tasks (T-1073) |
| `hq task note` | hq task edit --section, hq task tick (T-1073) |
| `hq tag ` | hq task edit --add-tag (T-1073) |
| `--overview` | hq ls tasks (T-1073) |
| `--now` | nothing: a new task goes to the end of Tasks (T-1073) |
| `NotificationCenterView` | RemindersPopover (T-893) |
| `snail` | the skunk, in its place among the animals (T-903) |
| `Fork Session` | Start Session from Its History… (T-408) |
| `accent bar between` | a line with a ring where it lands (T-437) |
| `Only Blocking and Doing` | Only Blocked and Doing (T-442) |
| `chevron.compact.down` | a chevron that shows or hides, a story filter button (T-442) |
| `Show Subtasks ›` | Hide Subtasks or Show Subtasks (T-442) |
| `Hide Done in Tasks` | View › Show Done or Hide Done: the Done toggle (T-471) |
| `Archive done stories after` | Archive All Done…: nothing goes on its own (T-537) |
| `archive.delayDays` | nothing: Archive All Done… (T-537) |
| `remind --important` | hq remind: every due reminder gives a banner (T-921) |
| `important reminder` | a due reminder: every one gives a banner (T-921) |
| `adds it important` | Return adds it (T-921) |
| `an important one is due` | one is due (T-921) |
| `due when important` | once due (T-921) |
| `--not-mine` | nothing: any session changes any task, and hq notes one it isn't on (T-1169) |
| `exit code 5` | nothing: a task the session isn't on changes, with a note (T-1169) |
| `Descriptions in Tasks` | Show Description on a task or its selected rows (⇧Return) (T-538) |
| `On the overview` | nothing: one list, the glyph says the status (T-471) |
| `In the Backlog` | the backlog status (T-471) |
| `top of the Backlog` | first in the list, the backlog a status (T-471, T-772) |
| `quick-add` | New Task… from the + in the Tasks header (T-772) |
| `Quick add` | New Task… from the + in the Tasks header (T-772) |
| `New Task line` | New Task… from the + in the Tasks header (T-772) |
| `new task's card` | New Task… from the + in the Tasks header (T-772) |
| `Search Backlog` | Search Tasks: one list (T-471) |
| `Move to Tasks` | Move Out of the Backlog (T-471) |
| `Mark Reviewed` | Dismiss (T-540) |
| `Copy Text` | Copy (T-540) |
| `Show Details` | Open (T-540) |
| `clickable()` | nothing: the arrow over controls, the hand over text links only (T-601) |
| `handCursors()` | nothing: the arrow over controls, the hand over text links only (T-601) |
| `trackHandCursor` | nothing: the arrow over controls, the hand over text links only (T-601) |
| `HandTrackingView` | nothing: the arrow over controls, the hand over text links only (T-601) |
| `PullRequestArt` | git-pull-request, a Phosphor icon (T-869) |
| `an SF Symbol` | a Phosphor icon (T-869) |
| `Tasks indigo` | one quiet gray tile for every section (T-906) |
| `No Sessions Shown` | the header line, Their projects are hidden · Show All (T-902) |
| `Nothing open. Add a task` | the header line, Nothing open · Show the backlog (T-902) |
| `tools/code-lint.sh` | tools/lint.pl code |
| `tools/grid-lint.sh` | tools/lint.pl grid |
| `tools/perf-lint.sh` | tools/lint.pl perf |
| `tools/io-lint.sh` | tools/lint.pl io |
| `build.sh --open` | nothing: the user restarts HQ (CLAUDE.md) |
| `tools/check-layout.swift` | tools/shots.sh layout |
| `tools/snap-order.swift` | tools/shots.sh order |
| `check-flow.sh` | nothing: the gate's summary is tools/gate-report.sh's, from its logs folder |
| `CHECK_SKIP` | UITEST_ONLY, APP_SNAPSHOT_PAGES, or the step's own tool |
| `CHECK_FAIL` | nothing |
| `CHECK_LOGS` | nothing: the gate's logs are in /tmp/HQ-check |
| `UITEST_BESIDE` | UITEST_SLOWDOWN, which scales waits and clock bounds |
