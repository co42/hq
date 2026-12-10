# hq — design history

The dated decisions behind each area of [DESIGN.md](../DESIGN.md), one line each under its §: the rule, its date and key, at most a clause of why. Grep a § or a key here; how HQ is now is in the area file. Then what was removed, so it doesn't come back, and the names that went with it.

## 1. Feeling and principles

- HQ is a cockpit: one page, everything else in a sheet over it (2026-11-04, T-46)
- Look reworked: raised cards on a canvas, a sky that follows the day (2026-11-05, T-218: the HQ file "HQ UI rework plan")
- A task moves only when the user, or a session through `hq`, moves it (2026-11-09, T-345)
- Siblings match: parts that do the same job are one DesignKit part (2026-11-07)
- One mark per meaning (2026-11-07)
- One list, the backlog a status in it (2026-11-16, T-471)
- No list of events to read once: the page shows state, what waits shows on what it's about (2026-12-01, T-893)
- One search field and one empty-search line for the Archive, Closed Sessions and Quick Open (2026-12-04, T-1148)

## 2. References

- GitHub's pull request colors dropped, merged's violet kept (T-1005)

## 3. Window and toolbar

- The window reopens where it was and at its size, one frame per screen setup (2026-11-11, T-373)
- Toolbar: New, Projects, Reminders, who waits, the search (2026-11-06)
- New, Projects, Reminders left to right, each on a glass of its own, Reminders where the bell was (2026-12-02, T-920, T-927, Co): one shared group moved its icons as Projects changed width
- Projects button with no arrow, its count in a gray capsule (2026-12-01, T-863, T-1005, Co)
- Projects as a popover that stays open (2026-12-01, T-910, Co): a menu closed after each pick
- One project shown is where new things start (2026-12-02, T-916, Co)
- Reminders button in the toolbar, orange with the prominent badge while one is due (2026-12-02, T-893, T-921): every due reminder needs the user
- Who waits in the toolbar, one glass group of faces (2026-11-20, T-655): option A of the v18 mockups
- Who waits on a solid orange fill (2026-12-03, T-1032): "+2" reads at 4.5:1
- Due reminders stay out of who waits, on Reminders, and add to the menu bar mark's count (2026-12-02, T-919, Co)
- Menu bar mark, orange with a count while something waits (2026-11-07, T-309); its menu (T-325)
- The menu bar mark blinks only while a session asks (2026-12-02, T-925, Co)
- Focus ▸ lists a team's sessions under its top card, a level in each (2026-11-11, T-411)
- Opening HQ from another Space takes the user there (2026-11-11, T-380): as macOS's own apps do (System Settings from the Wi-Fi menu)
- The search stays alone at the toolbar's end (undated): a flexible spacer left New adrift, `.automatic` and `DefaultToolbarItem(kind: .search)` didn't move it, centered clipped it at 756 pt
- Section bar in the toolbar, one header row (2026-11-07, T-326)
- What waits on the user in the section bar, after each section's name (2026-12-02, T-963, Co): the day's line moved where a click takes them

## 4. The page

- No title over the first section (2026-12-02, T-973, Co): the date was useless
- No scroll bar at the page's right edge (2026-12-02, T-974, Co): the section bar says where the page is
- Default order: Sessions first, Files and Artifacts last (2026-12-01, T-873, Co)
- The user orders the sections in Settings › Appearance › Sections (2026-12-02, T-924, Co)
- Roles first on Sessions' header (2026-11-11): it's opened the least
- Pull Requests ask GitHub every two minutes on screen (2026-11-10), and look for changes every 30 s between (2026-12-01, T-872)
- Tasks as one list with Backlog and Done toggles (2026-11-16, T-471)
- Tasks' Archive button a menu: Show Archive, Archive All Done… (2026-11-17, T-537)
- New Task on Tasks' header, last (2026-11-24, T-772)
- New File… and Import Artifact… as sheets, back to the item under them (2026-11-11)
- Every section folds; header controls one family (2026-11-05)
- A section's header pins under the toolbar (2026-11-17, T-542)
- A pinned header slims and joins the toolbar as one band (2026-11-20, T-644): option A of the v18 mockups
- No line at a pinned band's foot (2026-12-08, T-1233, Co)
- The toolbar's glass floats over the page's sky at rest (2026-11-24, T-800): the toolbar's own background showed at rest
- Pinned headers hand over as a table's group headers under Finder's toolbar (2026-12-03, T-980)
- Sections draw in the page's order, so a pinned band covers those above (2026-12-05, T-1149)
- Section tiles one quiet gray (2026-12-01, T-906, Co): color stays for state
- A toggle that is on is a solid gray capsule, `Ink.on` (T-1005, Co): as macOS draws the accent in a background window
- A link chip under a task selects, opens on a double-click, has its menu (2026-11-06)
- A row clicked in the modal selects there only (2026-11-11)
- Deleted from its own window, the window closes as it was (2026-12-04, T-1150)
- Empty sections: the header alone with a quiet line and a link (2026-12-01, T-902, Co): a big seal in a 170 pt card was ugly
- The window comes up at once, a loading line until the vault is read (2026-11-12, T-431)
- Never a spinner over a section with something to show (2026-11-16, Co)
- No disk reads on the main thread after launch (2026-11-16, T-486)

## 5. Session cards

- Grid of cards at least 340 pt wide, 4 columns at most, two lines per card at every width, pills shortening on a narrow card (2026-12-01, T-901, Co): two cards in a row at his HQ window, three at half his desktop.
- Repo · branch and model pills in the role chip's capsule, without a color (2026-11-13, Co).
- Model pill: family, short effort and the tokens its context holds (2026-11-13, T-446, T-475).
- Model pill before the first reply shows what it started on, never the effort alone (2026-12-02, T-930).
- State and its time in one capsule, `SessionStatePill` (2026-12-02, T-964, Co): one way to show a state, so the name gets the width.
- A team row's capsule drops its word at every width, keeping only its glyph and, while there's room, its time; its name a step smaller, its role chip down to its initial before the model chip goes (2026-12-08, T-1228, Co): room for Model + tokens.
- One row part, `SessionRowLine`, for the window's Its sessions and Closed Sessions, with the state capsule (2026-12-04, T-1148).
- A click on the capsule opens the window, on the answer form when HQ holds the prompt (2026-12-03, T-996, Co): the face focuses, the capsule answers.
- "Pinged" in the capsule while a ping waits on the user (2026-12-01, T-893).
- "Didn't start" or "Not reporting" 30 s after HQ opened the tab with no word from its Claude, with Start Again (2026-11-16, T-507).
- The start command typed once the shell is at its prompt, retyped only in the tab HQ opened (2026-12-03, T-1000): fish dropped a command typed early; a resume was retyped into its previous tab.
- The start command retyped once at 30 s before "Didn't start" (2026-12-01, T-887): a loaded machine lost the first one.
- Restart Session: /exit, then claude --resume in the same terminal, only on a click (2026-11-16, T-454, Co): an unasked restart would lose unsent input.
- Clear Conversation in the session's menu (2026-11-24, T-757).
- A team opens by its toggle, not the selection (2026-11-10, Co).
- An open team floats over the cards and sections below, drawn once over all sections (2026-12-05, T-1149, T-929).
- Card drags work as a task's: the cards hold still, a line with a ring where it lands (2026-11-11, T-437).
- After /clear the new conversation keeps the card (2026-11-11).
- The conversation before a /clear gives up its open tasks and stays out of Closed Sessions at rest, found by its search (2026-12-02, T-932, T-758, Co): over folding it under the live session or labeling it Cleared.
- Every open session is on the grid or in its team's card (2026-11-06).
- A session dropped on another asks Move Under, Above, Below or Make Root (2026-11-11, T-410, T-437).
- A drop acts on the session the card shows when it runs (2026-12-01, T-716).
- Hover lifts a card and never grows it; drags in a list formation (2026-11-11, T-438): growing cut a dragged card's ring.
- A click on a card's face focuses its terminal at once, no menu (2026-11-05).
- On two columns or more, ⇧ arrows move cards on screen only (2026-11-11, T-440).
- Background sessions focused through the Ghostty tab that shows them, stopped with claude stop (2026-11-09, T-327).
- Empty sessions outside Ghostty stay off the grid and leave no record (2026-11-09, T-354).
- Start Session from Its History… replaced Fork (2026-11-11, T-408).
- The session menu's order and items (2026-11-18, T-540).
- Rename… edits the name in its window and types /rename (2026-12-01, T-905, Co).
- Role ▸ types one line naming the role (2026-11-20, T-666).
- Close Team names sessions with background tasks; its one answer stops them (2026-12-01, T-830).
- Closed Sessions: the Archive's search field over names, tasks, roles, folders (2026-11-24, T-744).
- Closed Sessions as teams closed in the last 14 days, nothing archived (2026-11-24, T-770, Co): a Leader's Workers made the list long.
- Resume opens in the parent's Ghostty window and keeps the session's place (2026-11-12, T-450).
- Resume opens its team's card, so a resumed session never comes back hidden, folded (2026-12-08, T-1231, Co).
- Open when HQ quit: Reopen All in Closed Sessions, nothing else says it (2026-11-16, T-505, Co).

## 6. Pull requests

- One inbox, one full-width card grouped by what the user does next (2026-12-01, T-868, Co): option A of three mockups; it replaced the Reviews and Yours cards
- No line after a group's label, the lines between rows kept (2026-12-09, T-1245, Co)
- Replies group, from GitHub's unread notifications (2026-12-01, T-893): PR events stopped being rows to read once
- New comments mark on each row (2026-12-01, T-893, Co)
- Checks as one glyph, no words; a ring turning while they run (2026-12-01, T-870, Co)
- Every status of the last commit counted by state (2026-12-01, T-871)
- Waiting for review group: the user's PRs that wait for a reviewer (2026-12-02, T-936, Co)
- Approved PRs stay in Merge while checks run (2026-12-02, T-959, Co): an approved PR left Active for the length of a CI run
- Date column, its tooltip saying what the date is (2026-12-02, T-939, Co)
- Review seal before the pill's words; "Changes requested" names who in its tooltip (2026-12-02, T-945, Co): as on a task's PR chip
- A review approved by someone else still waits for the user: "Waiting for you", who approved in the tooltip (2026-12-02, T-941, T-946, Co)
- No title line, the filter and drafts in a foot line; stacks fold to their base's row; under 900 pt the date and key end the byline (2026-12-02, T-961, Co): at 756 pt the right columns took 45% of the row, and Fix held four PRs of a stack with nothing to fix
- `hq ls prs` lists what the card lists, one source (2026-12-02, T-941, T-961)
- Drafts and waiting on others show whole, no Show N More (2026-12-02, T-972, Co): it offered rows already drawn
- Groups fold at five during a search (2026-12-02, T-955, Co): each keystroke paid for every match
- Dismissed is its own group, folded (2026-12-03, T-1039, Co)
- A team's request on the user's own PR makes it a review (2026-12-04, T-1074)
- A check that stands for a review is left out by its name's word "review" (2026-12-04, T-1065, Co): the rule, no names; pending ones kept "Checks running" for days (T-822), failing ones put PRs in Fix (T-944)
- One `PageRow` for PR, file and artifact rows, the task list's highlight; one "no session" mark everywhere (2026-12-04, T-1148)
- Link to Session in the row's menu (2026-12-04, T-1150): moved from the PR window's Link menu
- A PR with a reminder to come waits in Dismissed until due (2026-12-05, T-1119, Co): it showed nowhere until then
- Every pill in Dismissed is quiet (2026-12-05, T-1171)
- Dismiss and Bring Back on every PR the user wrote or reviews, in every group; Replies keep Mark as Read (2026-12-08, T-1216, Co): a review given or a snoozed PR had no way out
- A dismissal is a snooze with no end; a snoozed PR has its own Snoozed group and fold, its pill saying until when (2026-12-08, T-1216, Co): Dismissed mixed both
- Snooze ▸ on a PR in place of Remind Me…, the When picker's times and Custom…; the window's header a Snooze pull-down; a snooze out of the Reminders popover's Upcoming (2026-12-08, T-1217, Co): a PR's reminder only ever said "later"
- PR, file and artifact rows share their columns; one face per row (2026-11-05)
- PRs the user reviews include those they reviewed, `reviewed-by:@me` (2026-11-06)
- Order: latest first, a review by when it was asked (2026-11-06)
- A review comes back on a new commit or a new request (2026-11-11)
- Show Drafts for drafts that ask the user's review (2026-11-13, T-457)
- No hairline above a card's foot line, on PRs and Files: lines only between rows (2026-12-10, T-1297, Co)
- Context menu: Open, Open on GitHub, Start Review Session…, Dismiss, Link, Remind Me…, Copy (2026-11-18, T-540)
- Open group grows to 20 rows, then scrolls inside (2026-11-20, T-527)
- Stacks: PRs on another's head branch stay together under their base (2026-11-20, T-570): option A of the mockups
- Dismiss a review until it changes; Bring Back clears it (2026-11-20, T-693, T-710)
- A stack cut at the fifth row runs on behind Show N More (2026-11-24, T-767)
- A stack's line runs between its tiles, never across one (2026-12-07, Co): it showed through the quiet tiles' glyphs
- A stack's base's kind tile counts and toggles it, on in gray while open (2026-12-08, T-1207, Co): "+3 stacked" took the byline's room for a control the tile could be
- Dismiss on the user's own PRs, until a commit or someone's review or comment (2026-11-25, T-818, Co): as on a review
- Under All, the reviews the user gave wait on others (2026-12-01, Co): nothing for them to do until a re-review is asked
- Next Review goes to the next PR of Review, around (2026-12-01)
- An artifact's title is its published page's `<title>`, captured only from a publish (2026-12-03, T-1029)
- File and artifact rows of one line, 32 pt (2026-11-05)
- No kind tile on the Files and Artifacts cards (2026-12-01, T-907, Co): each card holds one kind
- Filters show every row they leave (2026-11-11)
- Each Files card takes its own height (2026-12-02, T-958)
- A file or artifact whose tasks all left is put away (2026-11-24, T-776, Co)
- Put away files fold into an "archived" foot line (2026-12-03, T-1040, Co): 22 of 32 artifacts were gone with nothing saying so
- Files counts: rows listed at rest, all in the projects shown while filtered (2026-12-05, T-1067)

## 7. The outline: Tasks and Backlog

- One list: the Backlog's section went, the backlog is a status, at any level, with four statuses (2026-11-16, T-471)
- Raised means now: a backlog card is flat, as a done one (2026-11-16, T-471)
- Each task a card, each story a block; cards reach the section's edges, no lines between tasks (2026-11-10, T-372)
- No edge for a state on a card (2026-11-10, T-1005): a doing edge was too loud, the glyph says Blocked
- A top-level task without subtasks is a one-line card, 44 pt, its title semibold; 16 pt around a story (2026-12-01, T-864, Co): 36 pt was a bit small, two lines nearly doubled it, 24 pt around a story a third too much
- 8 pt between every card, stories too (2026-12-10, T-1289, Co): with every top-level task one header, the 16 pt around a story read as uneven spacing
- A story's header is one line, its title first, 12 pt of padding on four sides (2026-12-02, T-962, Co)
- A story is one block, its header bare on its tray; 12 pt padding in every card and header; a story's subtasks 24 pt in (2026-12-03, T-991, Co): the story's own card made a folded story a card in a card
- A selected story or block rings its whole tray, its subtasks too (2026-12-08, Co): the ring round its header alone looked like a subset
- Its tint fills the whole tray too, under the cards in it (2026-12-08, Co): the ring round the tray with the tint behind the header alone still read as a subset
- A tray is painted as a card; a selection fades nothing (2026-12-04, T-1147, Co): the outline and the shadow show the depth
- The outline is one flat AppKit table, a change one diff of row ids (2026-12-04, T-1118)
- A card is the same at rest and under the pointer; the whole card drags, no grip (2026-11-10, T-372)
- The face in a slot at the start of every card's line, a plain avatar with no session (2026-11-10, T-372): third preview
- A subtask whose session is its parent's shows its face (2026-11-13, T-452): a blank slot read as no session
- The description button (`text-align-left`) beside the chevron (2026-11-10, T-372): fourth preview
- The key always on its quiet pill, everywhere a task's key shows (2026-12-01, T-874, Co)
- The title before the chips: tags, then the project, hide first (2026-12-02, T-968): at 756 pt titles cut while their chips stayed whole
- A task's age in its status on every card and header, every status (2026-12-05, T-1120, Co): a top-level doing task's alone before (T-934)
- Time in status in minutes and hours on its first day, its tooltip since when and when it was made; a row refreshes only when its text changes (2026-12-07, T-1188, Co): nothing showed on a first day
- Every task has a date for its status: the scan dates an undated one from the edit log, else `created`, the one time ever, then from its note's date alone (2026-12-07, T-1188, Co): "just set a date", 13 of 32 doing tasks had none
- Progress counts every task under it, never itself, the backlog apart under an active task (2026-12-07, T-1185, Co): it counted leaves
- Every top-level task a two-line 58 pt header, its face 32 pt beside both lines, story or not, open, folded or blocked (2026-12-07, T-1184, Co): one-line cards, open and folded stories had three heights
- A header's end on its title's line, its second line the header's whole width under it (2026-12-07, T-1184): centered on both lines, the end's kept room hid a header's project and tags at 756 pt
- Progress as segments on every task with subtasks, in a column on a subtask, on a header's second line (2026-12-07, T-1185, Co): a bar and "1/3" showed only on blocks and folded stories
- How many tasks under a task are blocked themselves, a click lists them (2026-12-07, T-1187, Co)
- A line's end in columns per level: chevron, time, progress, blocked, then PRs (2026-12-07, Co): ends didn't line up
- PRs at rest; other links, the description button, a story's filter and an open chevron under the pointer or selected, in kept room (2026-12-07, T-1183, Co): ends were crowded
- Progress as a part per state, each as wide as its count, one 3 pt gap between two, on every bar (2026-12-07, Co): "a space only between different statuses, always there and the same size"
- No "1 of 7 done" on a header, no "3/7" after a subtask's bar: the words in the tooltip (2026-12-07, Co): "bar is enough"
- Doing and blocked counts as a mark and a number, "◐ 7", "⊖ 2", no words (2026-12-07, Co): "● 1 doing" and "● 1 blocked" were noisy
- A task's time on a quiet pill as its key's, every pill as wide; on a header the time and chevron centered on its 58 pt, its second line up to the time (2026-12-07, Co): the time sat high on a header's first line
- A header's whole end centered on it, PRs, links and buttons too (2026-12-07, Co): "should be all aligned like on the right"
- The chevron on every task with subtasks, open or folded, at rest too (2026-12-07, Co): "the toggle subtask should never be hidden"
- A task's time hidden at rest, shown with its links and buttons in its kept column (2026-12-07, Co): chosen over swapping it for them under the pointer
- A header's second line from under its key, its status glyph centered on the header (2026-12-07, Co): "move progress under task number", "center vertically task status"
- The links and buttons that fade in keep no room: over the line's end, what they cover fading out under them over 16 pt, the row's own fill through it (2026-12-07, Leader): with the end centered, kept room cut a header's chips at 756 pt
- What's blocked keeps no column, shown only on a task that has some (2026-12-07, Co): a sibling's blocker left a hole between a row's PRs and its time
- The links and buttons that fade in sit before what's blocked, the progress and the PRs, over the title's end, and cover none of them; on a header they stop after its second line's progress and blocked count (2026-12-10, Co): the progress vanished under the pointer
- A subtask's progress keeps room only on a task that has one, as what's blocked (2026-12-10, Co): a sibling's progress left a gap under the pointer
- The chevron shows or hides subtasks; a story's filter button keeps its Blocked and doing tasks, between the description button and the chevron (2026-11-12, T-442, Co): the chevron's three modes didn't work as expected
- No "N ready" on a story's progress line (2026-11-11): ready is the rest, its accent mark the loudest on every story
- A block's header on its tray, a tray's padding on both sides, one column per level (2026-11-11, T-422, T-445): sharing the story tray's right edge left no right margin
- The key takes the list's longest key's width (2026-11-11)
- Selected: a 2 pt accent ring and a faint tint (2026-11-10)
- Several tasks selected: ⌘-click, ⇧-click, X (2026-11-20, T-568, Co): one at a time from 2026-11-10 while moving several crashed
- No second ring: the focus not selected gets the hover fill (2026-11-20, T-708, Co): two highlights on one card were useless
- The focus stays while tasks change, and comes back with Tab (2026-11-20, T-712)
- No task types (2026-11-06; `hq` and its skills 2026-11-09, T-220): not used
- A Blocked task's glyph stays its status; no line for blocked by (2026-11-10, T-372)
- A Blocked task holds what's under it (2026-11-11)
- A reason is one line, as a title (2026-12-01, T-780)
- Edit Reason… (2026-11-24, T-760)
- A held ⇧→ ⇧← does nothing more (2026-11-06)
- ⇧↑ ⇧↓ step over hidden siblings (2026-11-16, T-479)
- Escape in a task's window ends an edit before it closes (2026-12-04, T-1150)
- ⇧⌘B at any level; a task marked done or moved to the backlog with its toggle off leaves at once, ⌘Z brings it back (2026-11-16, T-471)
- ⇧⌘B in a task's window acts on the selected subtask (2026-11-11)
- Descriptions shown one task at a time, no toggle for all (2026-11-16, T-538)
- A double-click puts the editor's caret on the source under it (2026-11-09, T-368)
- The description editor's accent outline 4 pt around the text (2026-11-16, T-469)
- The description editor grows to 480 pt, then scrolls (2026-11-10): the row doesn't move
- A description shows whole blocks up to its 20th line (2026-11-16, T-368): 20 lines since 2026-11-05
- Links at the end of a card's first line, one family (2026-11-10, T-372)
- A PR's state as one glyph, CI first (2026-12-02, T-945, Co); orange when it waits for the user's review (T-946)
- A link HQ hasn't fetched shows its kind's icon, gray (2026-11-11, T-433), its number on a card (2026-11-13, T-449)
- "+1" opens its menu, as "+N" (2026-12-01, T-888, Co): it opened a PR he couldn't see first
- Link tooltips wrap at 64 characters (2026-11-11, T-429): a Slack message's first line can run for a paragraph
- New Task… opens a sheet of its own (2026-11-08, T-332)
- New Task…'s title lists statuses, projects and tags after `#`; a new top-level task goes first (2026-11-24, T-772, Co)
- New Task…'s description in the markdown editor (2026-11-16, T-469)
- A search shows hidden backlog and done tasks; no filters (2026-11-16, T-471)
- Nothing moves on its own: a status change never moves a card (2026-11-09, T-345)
- Stories go to the Archive only by hand, Archive All Done… (2026-11-16, T-537)
- HQ takes ⌃⌘A before the menus (2026-11-16, T-533): AppKit fell to Go › Archive while the item was off
- One order for the list (2026-11-16)
- The cards hold still under a drag: a line where it lands, a ring on the card it drops onto (2026-11-10, T-372): the cards parted as the pointer came near, so nothing could be dropped onto one
- A dragged card lands where it's let go; the drag image is the card alone (2026-11-10)
- Tasks dropped on a task ask in a menu (2026-11-10, T-391)
- The rows hold still until AppKit ends a drag (2026-11-09, T-353): a crash
- A task's chip dropped on a session's card links it (2026-12-05, T-1069)

## 8. The modal

- The modal never wider or taller than the window; a form's fields scroll, its buttons stay (2026-11-17, T-544, T-564).
- One header bar rule for every header, asked of Co before it changes (2026-11-18, T-540, T-569).
- Escape is a form's Cancel (2026-11-11).
- A field with the keyboard ends its own edit on Escape first, HQ taking the key before the field does (2026-12-02, T-912, T-889).
- Copy copies the item's link when it has one (2026-11-20, T-619, Co).
- The main button goes gray in a background window, on purpose (2026-12-03, T-1032, Co).
- The main button as tall as the header's other controls, the accent under its glass (2026-12-10, T-1258, Co).
- Find in the page, in every web page HQ shows (2026-12-01, T-876, Co): as a browser does.
- The find bar floats at the page's foot (2026-12-02, T-923, Co): as Safari's and Preview's.
- Every frame searched, the page's first (2026-12-02, T-876): claude.ai draws an artifact in a cross-origin frame.
- The shown match scrolls to the middle whatever scrolls it; only the last key scrolls; removed marks leave nothing painted (2026-12-03, T-994, Co): on a PR it marked matches and didn't move, and jumped around on the first letters.
- Mark repaints wait for WebKit's frames, not a clock (2026-12-04, T-1070).
- A file's window has the same find bar, over the rendered note (2026-12-02, T-922, Co).
- A page whose web process ends reloads once; a second end in a minute shows the failure (2026-12-03, T-1026).
- One signed-in web view for PRs, issues and artifacts, differing by site (2026-12-04, T-1077).
- A PR's page in a web view: no leaving HQ to read or review (2026-11-05).
- Task window drawn as Things and Linear draw a to-do (2026-11-11, T-422).
- "Subtask of" with the parent as a link (2026-11-16).
- Since when a task is in its status, in its window and as its age on Works on lines (2026-12-05, T-1120).
- A task window's progress line, subtasks as the list's own outline, the new subtask's card, related tasks listed (2026-11-10).
- What blocks a task in one row (2026-11-24, T-760, Co).
- Links lists every kind (2026-11-11, T-433).
- A session window's model pill beside its state; the header keeps only its controls (2026-11-18, T-602).
- Randomize Face out of the session's menu into its window's header (2026-11-18).
- A prompt HQ doesn't hold says why, with Focus (2026-12-03, T-985).
- Works on as `TaskLine`; Started by as `SessionLinkChip` (2026-12-04, T-1148).
- Its sessions in the session window, as a task's Subtasks (2026-11-11, T-411).
- A note rendered on a card (2026-11-16, T-470).
- The note's card 760 pt, with Widen on the card, not in the header (2026-11-16, T-523, Co): 680 read narrow.
- A note's edit saves on Escape or ⌘Return (2026-11-05), and on leaving it (2026-12-04, T-1150).
- One Links group in every item window; a web page's links on the line above it; a PR's Link… is the task finder, its menu of open tasks and Link to Session gone from the window (2026-12-04, T-1150).
- A PR window shows its row's own pill (2026-12-04, T-1066, T-1150).
- An artifact's Reload arrow turns while it loads (2026-11-06).
- Next Review in a PR's window, the next of the Reviews list (2026-11-13, T-456); it only moves on (2026-11-18).
- The Archive as Mail's search over its archive (2026-11-16, T-471).
- An archived task's window, read only (2026-11-16, T-525).
- Expanded table or diagram over the sheet (2026-11-16, T-490).
- Start form: Role, Model, Parent and History pop-ups (2026-11-11, T-408); Model and Effort, Claude Code's own first (2026-11-13, T-446).
- Start form: a closed top card stays in Parent, off (2026-12-05, T-1066).
- A form's Cancel goes back to the window it was opened over (2026-12-04, T-1148).
- Roles modal (2026-11-11, T-415); the role's path under its name (2026-11-13, T-451): above it read wrong; Starts on Model and Effort (2026-11-13, T-446).
- A role's text saves on leaving its editor (2026-12-04, T-1150).
- The answer form for questions HQ holds (2026-12-02, T-976).
- Review, not Submit, as the answer form's last tab (2026-12-03, Co).
- An option's preview drawn as a note draws it (2026-12-03, Co).
- Over a form the box's title says only what it asks; under it nothing of the terminal (2026-12-03, Co).
- A held prompt comes back after HQ restarts; permission buttons as the terminal's (2026-12-03, T-990).
- Escape steps back one layer in the answer form (2026-12-03, Co).
- A long answer body scrolls inside the form (2026-12-03).
- Close Session types /exit after Escape and Control-C; a session waiting on the user gets no keys (2026-11-11, T-443).
- Keys only to a terminal whose Claude runs that session (2026-12-03, T-979).
- Close asks first when Claude runs background tasks (2026-12-01, T-830).
- The tags' +, its field and New Project's field are chip-tall on the labels' middle: a click moves nothing (2026-12-10, T-1259).
- Every scroll view in a window, popover or picker takes the overlay bar at its window's right edge: a bar shown always moved Roles' text and sat inside its margin (2026-12-10, T-1296, Co).

## 9. Markdown and Mermaid

- Editor and viewer one look: same fonts and heading sizes (2026-11-09, T-368)
- Done items secondary, behind the open ones (2026-11-09)
- Switching to the editor moves no text (2026-11-10)
- The editor's box grows and the page follows (2026-11-11, T-378)
- One part, `MarkdownSurface`, for every place that shows or edits markdown (2026-11-16, T-469, Co: "the same display and editing")
- Mermaid in HQ's look, on the cards' color, edge labels included (2026-11-16, T-469, T-509): as Obsidian does
- Tables: sized columns, sideways scroll, Expand; a cell never scrolls its table (2026-11-16, T-460, T-490)
- A note keeps its card and title while editing, `# Title` in Title 1 (2026-11-16, T-470)
- No inner scroll bar in a window's editor, Widen and Narrow on a note card (2026-11-16, T-523, Co)
- Task keys and HQ `[[links]]` open in HQ; a typed mark wraps the selection; `[[` and `T-` completion (2026-11-16, T-368)
- ⌘B, ⌘I and ⌘K are Format's keys only while an editor has the keyboard (2026-11-16, T-513)
- Every other blank line is a whole line in the editor (2026-11-17, T-550)
- More spacing: 16 pt between blocks, 6 between items, 2 between lines, no setting (2026-11-17, T-529, Co): 12, 4 and 0 before
- A form's editor scrolls the caret's line into view (2026-11-24, T-778): a half screen at zoom 1.15 hid the last line under the buttons
- GitHub references link to GitHub (2026-12-03, T-987)
- The empty last line counts toward the box's height (2026-12-03, T-1034)
- No scroll bar until the text outgrows the box (2026-12-04, T-1045): one flashed while a row caught up
- One grammar for editor and viewer, `MarkdownSyntax` (2026-12-04, T-1075)
- Only a plain double-click edits; every link HQ draws opens in HQ (2026-12-04, T-1150)
- Completion opens only on what's typed at the caret (2026-12-05, T-535)
- Highlights in table cells; a missing vault image looked for again (2026-12-05, T-1068)

## 10. Faces

- Faces are animal heads by default, people in Settings › Appearance › Faces (2026-12-01, T-862, Co): style A of three mockups
- Every animal reads as itself at every size on every background; the skunk added without moving any session's animal (2026-12-01, T-903, Co)
- An animal's background a hue apart from its main color, CIELAB ΔE ≥ 24 (2026-12-01, T-903)
- People and animals share one pen and one set of hats; an animal's main color is its main shape's; the people gallery in any style (2026-12-04, T-1077)
- People's skin tones in three groups by CIELAB lightness; a new face shares no background, headwear or tone with an open one (2026-11-08, T-293)
- A face acts on the press (2026-11-05): AppKit takes it, so no row waits out a double-click
- No badge on the maker's face on a file row (2026-11-11)
- A team's small faces, 26 pt, carry their state as a badge (2026-11-11, T-409)
- The toolbar's faces of who waits carry the badge, a ping's a bell (2026-11-20, T-655)
- Faces take each theme's tiles and clothes, skin, hair and fur natural, the same indices in every theme (2026-12-09, T-1243, Co)
- Each animal's whole drawing centered top to bottom, hats left as they fall (2026-12-10, T-1292, Co): its main shape at a fixed point sat beaked and trunked heads low
- A face fitted with what it wears, every face wearing one, hats on eyes that stick out, three synthwave gadgets in the draw (2026-12-10, T-1293, Co): tall hats were cut by the tile, and the hippo's eyes painted over its hat
- Hats as wide as the head at their brim, a real pirate hat and beret, a bright flower, the walrus and capybara for the ladybug and crab, space and dev gadgets (2026-12-10, T-1293, Co): hats overhung round heads, the pirate hat and beret didn't read, the ladybug and crab made no face

## 11. Waits, pings and reminders

- No list of events: each wait shows on what it's about (2026-12-01, T-893, Co): the plan "Notifications without the center"
- Looking at a session's terminal reads it (2026-11-20, T-697, Co): focusing its window and selected tab is enough
- Due reminders stay out of who waits, the Dock badge and the sky (2026-12-02, T-919, Co)
- The Reminders popover from the toolbar and ⌘J (2026-12-01, T-893, Co): option A of the plan
- The popover's scroll bar at its right edge (2026-12-02, T-917, Co)
- No Important: every reminder is alike, each due one with a banner (2026-12-02, T-921, Co)
- No reminder is ever selected; a double-click edits it in place (2026-12-02, T-918, Co): the editor had a When button, an Important toggle, Cancel and Save
- New Reminder… as a sheet of its own (2026-11-07); a copied Slack link names it (T-313, T-333)
- Remind Me… on a task, PR, file or artifact (2026-11-09, T-343)
- `hq ping` whenever the session waits on the user to act or they asked (2026-11-20, T-705); the session's state, one at a time (2026-12-01, T-893)
- GitHub adds nothing to the waits; HQ's own news has no row (2026-12-01, T-893)
- Banners, with their sound, for what waits on the user, HQ in front or not (2026-11-20, T-657, Co)
- A banner names who or what, its picture on its right (2026-12-02, T-911, Co): a sender's picture on the left needs a communication entitlement HQ's signing can't have
- A banner click opens its item (2026-11-20, T-690); a held prompt opens on the answer form (T-976)

## 12. Look

- Slate palette, one hue one meaning; the needs-you sky warm, no violet (2026-12-03, T-1005, Co): picked among Stock, three tuned families and three of its own, in the mockup HQ Colors
- A Synthwave theme: night-violet neutrals and Outrun's sky, its top part only (2026-12-08, T-1036, Co): the first piece of the synthwave look, the rest waits for Co's picks
- Synthwave's Texture: Film Grain (the default), Scanlines or None, through both lights, dark and light (2026-12-08, T-1036, Co): picked over sun slices and scanlines on the top alone; Slate has none
- Scanlines are Synthwave's default texture, Film Grain one choice of three (2026-12-10, T-1036, Co): as the user runs it
- Film grain strays lighter and darker than the light, at full strength, not only darker by 45% (2026-12-08, T-1213, Co): on his screen it read as a fade, 1.5 in 255 against the scanlines' 6.5
- One file per theme names every color and face, `ThemeSpec` (2026-12-08, T-1214, Co): "a central place to change all colors per theme, super simple"
- Synthwave in Geist, its numbers and keys in JetBrains Mono, each on SF's line (2026-12-08, T-1212, Co): picked over Figtree, Outfit and Manrope on the proof page; Space Grotesk, Space Mono and Exo 2 read too weird
- AppKit row text centered by its capitals (`TextLine`), not its font's box (2026-12-08, T-1221, Co): Geist's box sat its title 2 pt above the key
- AppKit text only through DesignKit's text parts, `KitField` and `TextLine`, held by a lint (2026-12-08, T-1226, Co): "I do not want to complexify the whole code base just to change a font"
- Synthwave's roles, label hues and lights in Night drive's neons, motion its cyan, faces' backgrounds kept (2026-12-08, T-1214, Co): each through Slate's recipe, 4.5:1 and 7:1 checked in both themes
- One `Ink.Paint` per color meaning; cards take the recipe's wash and 35% edge; Frosted drops SwiftUI cards' contact shadow (2026-12-04, T-1077): the `…NS` twins and the role aliases went
- Chips are neutral capsules, color only in their mark (2026-12-04, T-1077, Co)
- Look's lights each behind a switch with a strength in Settings › Appearance, Co's defaults (2026-11-24, T-642, Co)
- The sky redraws when its mood, strength or the accent changes (2026-11-24, T-790): the page kept its first mood
- Done task cards and trays on the page's own color (2026-12-04, T-1085, T-1125, T-1147, Co): they caught the sky's light
- No size a step off the scale; chip text 6 pt from its ends (2026-12-04, T-1072, Co): 8 cost full cards their chips
- View › Zoom lays out at once (2026-11-11, T-432)
- The column centers in the width the scroll view leaves (2026-11-13, T-436)
- Every icon Phosphor's, bold; status glyphs at a box that makes a 14 pt ring (2026-12-01, T-869, Co)
- Numbers in the mono face everywhere, a mono run inside a line of words; identifiers never localized (2026-12-08, T-1209, T-1211, Co): monospaced digits in SF weren't mono, and "on #5 849" grouped a PR's number
- A glyph button takes a click anywhere in its slot (2026-11-16, T-487)
- The working glyph turns, as GitHub Actions (2026-12-02, T-978, Co)
- A ring turns while something runs, `SpinningIcon` (2026-12-01, T-870)
- Every change lands at once, the motion drawn on top (2026-12-04, T-954, Co): it replaced rows that held each change until AppKit's slide landed (T-503, T-534)
- A move by keys and a drop land without motion (2026-11-16, T-514)
- A row view AppKit no longer tracks goes at the next layout (2026-12-02, T-960): a row moved half off the window left its old view below the outline
- A card's fold chevron is its own button; a card drags from anywhere, no grip (2026-11-10)
- The pointer as macOS does: the hand only over links in text (2026-11-18, T-601, Co)
- A hover plate on every small control (2026-11-20, T-637, Co): option A of the mockups
- A task card has no fill under the pointer: only the control lights (2026-11-20, Co)
- Tooltips while HQ is behind (2026-12-03, T-1030, Co): a failed PR's checks showed nothing from another app
- A test copy behind shows no tooltips, lets clicks through, draws over no app (2026-12-04, T-1109)
- Every UI run checks each window has HQ's window settings (2026-12-04, T-1077)
- Settings › Appearance › Appearance: System, Light or Dark for the whole app (2026-12-10, T-1298, Co)

## 13. Commands and keys

- Quick Open typed: a Top Hit, then three of each kind, ranked in tiers (2026-12-02, T-966, Co): Co's pick from the windows proposals
- ⌘Return in Quick Open's field taken as a key equivalent (2026-12-02): AppKit's text view made it a newline
- Quick Open's last row searches the Archive; archived tasks aren't listed (2026-11-16, T-471); its footer names no ⌘Return action (2026-12-05, T-1069)
- Format's items and their keys on only in a markdown editor (2026-11-16, T-513)
- View's zoom items zoom an expanded diagram (2026-11-16, T-490)
- Show/Hide Backlog and Done in View, as the Tasks header's toggles (2026-11-16)
- Session's Model, Effort and Role on while a running session waits (2026-11-20, T-694)
- Session's moves: Move Up, Move Down, Indent, Outdent (2026-11-11, T-437); Move Right and Left on columns (T-440)
- Task's menu acts on every selected row (2026-11-20, T-568)
- A task window's keys act on its selected subtask (2026-11-11)
- Tooltips show sooner than AppKit's second (2026-11-10)

## 14. Words

- Backlog is a status (2026-11-16, T-471)
- Asks, Permission and Plan ready as a state capsule's words, the sentence in its tooltip (T-964)
- Update, Read and Later as a notification's words went with the notification center; Done and Later are a reminder's (T-893)

## 15. Setup, health, Settings

- One rule judges the plugin, Ghostty, the vault and GitHub in the setup sheet and Settings alike (2026-12-04, T-1150)
- Open at login on from the first launch, the switch reading back what macOS has; leaving a project's name field renames it (2026-12-05, T-1067)
- Appearance › Faces: Animals or People (2026-12-01, T-862)
- Appearance › Theme: Slate or Synthwave (2026-12-08, T-1036, Co)
- Synthwave’s own accent, a hot magenta, for selection, links, the unread dot, drop targets and SwiftUI’s controls; Slate keeps the Mac’s (2026-12-08, T-1227, Co): the Mac’s blue jarred on the night
- A pop-up’s value and arrows in the text color in every theme, never the accent (`PopUp`, 2026-12-09, T-1240, Co): magenta on a pop-up read as selected
- A segmented choice’s selected segment in the system’s gray, never the accent (`Segments`, 2026-12-10, T-1258, Co): the same magenta as the buttons
- Buttons in the text color in every theme (2026-12-10, T-1258, Co): a push button on the system’s plate, a group’s action secondary with the hover plate; magenta text floated on the cards
- Appearance › Texture, under the Theme while it's Synthwave: Film Grain, Scanlines or None (2026-12-08, T-1036, Co)
- Appearance › Sections orders the page (2026-12-02, T-924)
- Appearance › Sky, the lights and the cards' looks, each with its strength (2026-11-24, T-642)
- Settings › Projects, as Internet Accounts (2026-12-01, T-863)
- Deleting a project counts the reminders that name it (2026-12-02, T-926)
- Settings › Claude: Installed only at the app's version, else Update (2026-12-02, T-931)

## 16. Parts, gallery, sample data

- `PickList`, one search-and-pick part for Link…, Blocked By…, After… and Link to Task… (2026-12-04, T-1148)
- `pushButton()` and `groupAction()`, every window button on them and a lint for the rest (2026-12-10, T-1258)

## 17. Review

- Snapshots draw 756 pt in light only (2026-12-03, T-1037, Co): dark has no layout of its own
- No VoiceOver code (2026-12-04, T-1081, Co): its two users don't use it

## 18. Interactions

- Context menus: one builder per kind, four groups in order, asked of Co before they change (2026-11-18, T-540)
- Open in Obsidian on a task's menu (2026-11-20, T-617, Co): as a file's
- Start Review Session… and Dismiss on a review's link chip (2026-11-25, T-818)
- Status ▸, Project ▸ and Color ▸ one part each; `PickList`; the plain avatar offers Start Session…; a closed session's row opens on a double-click (2026-12-04, T-1148)
- A row in a session's Made and linked has the link chip's menu; an archived subtask's menu names its story; its window closes as it was when deleted (2026-12-04, T-1150)
- Delete goes through the Trash, or not at all (2026-11-25, T-805); a note the Trash refuses for permission is written again as HQ's own and tried once more (v19.2): macOS lets HQ move out only the notes it wrote in Obsidian's iCloud container
- A control inside a row is its own: its clicks never count toward the row's double-click (2026-11-18, T-572); the same in rendered markdown (2026-11-20, T-573)
- Nothing appears under the pointer on a task card (2026-11-10)
- ⌘-click and ⇧-click on task cards (2026-11-20, T-568)
- Tables in rendered markdown scroll sideways, expand and sort (2026-11-16, T-490)
- Widen or Narrow a note's card (2026-11-16, T-523)
- Images in rendered markdown expand as a diagram (2026-11-16, T-368)
- A card's fold chevron and a story's filter button (2026-11-12)
- A face focuses its terminal even when HQ holds the prompt; the state capsule opens the answer form (2026-12-03, T-996, Co)
- A team's toggle on its card; sessions dropped between cards land there (2026-11-11); each toggle click acts at once (T-441)
- PR stacks fold behind their base; foot lines show drafts, waiting on others, dismissed and archived (2026-12-02, T-961)
- The answer form's options take 1–9, ↑ ↓ and Space (2026-12-02, T-976)
- In the answer form, Escape steps back and closes on the first question; typed text adds to a multi-select's ticks; Escape in a field leaves it (2026-12-03, Co)
- An option picked again keeps Type something's text aside (2026-12-04, T-1074): it took the text back as the choice
- A role's row in Roles (2026-11-11)
- No reminder is ever selected, a double-click edits it in place (2026-12-02, T-918)
- Tasks' Backlog and Done toggles (2026-11-16, T-471); the Archive button a menu (2026-11-17, T-537)
- A team's closed sessions fold under its top session in Closed Sessions (2026-11-24, T-770)
- A banner click opens its item (2026-11-20, T-690)
- A face in who waits focuses its terminal and reads its pings (2026-11-20, T-655)
- A face in who waits for a ping from a session HQ doesn't know reads it on a click (2026-12-10, T-1174): its tooltip promised the reminders, which never list pings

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
| A task card's quiet fill under the pointer | T-637 (2026-11-20, Co) | only the control under the pointer lights up, with its plate; the card shows its links and buttons, no fill (§7) |
| The kind tile on the Files and Artifacts cards' rows (teal for a file, indigo for an artifact) | T-907 (2026-12-01, Co) | each card holds one kind: the maker's face, then the title; mixed lists keep the tile (§6) |
| Glass background: the page and sheets on Liquid Glass over what's behind the window, a switch and a strength in Settings › Appearance (and before it, v16's glass canvas, T-522) | T-642 (2026-11-24, Co) | removed after trying it: the page stays on its gray canvas with the sky |
| Settings › Projects' section per project with one Folder (Choose…) and a comma-separated GitHub field; "Folder and GitHub…" on a project chip | T-863 (2026-12-01) | a list of projects beside the selected one: several folders and repositories, rename, delete; Edit Project… on the chip |
| The Reviews and Yours cards side by side, each with its filter (Reviews: Not Approved, Waiting for You, All; Yours: Not Dismissed, All), View › Reviews, Show Drafts in Reviews and Yours; the status as two lines of words | T-868 (2026-12-01, Co) | one inbox grouped by what to do (Review, Fix, Merge, Waiting on others, Drafts), one filter (Active, All), a state pill and a checks glyph |
| SF Symbols, and the drawn PR glyph (`PullRequestArt`) | T-869 (2026-12-01, Co) | every icon is Phosphor's, bold, fill for discs and on states (§12, Icons) |
| The snail, among the animal faces | T-903 (2026-12-01, Co) | too small to read at 16 pt even redrawn; the skunk took its place in the draw |
| The ladybug and the crab, among the animal faces | T-1293 (2026-12-10, Co) | they made no face; the walrus and the capybara took their places in the draw |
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
| A task card the same at rest and under the pointer, every link and button shown at rest | T-1183 (2026-12-07, Co) | PRs at rest; files, pages, Slack, the description button, a story's filter and an open chevron under the pointer or selected (§7) |
| A one-line top-level card (44 pt), a story's one-line header (46 pt open, 74 folded, its progress line under it folded) | T-1184 (2026-12-07, Co) | every top-level task a two-line 58 pt header, its progress on its second line (§7) |
| Progress in words beside its bar: "1 of 7 done" and "● 3 doing" on a header, "3/7" after a subtask's bar; a segment per task | 2026-12-07, Co ("bar is enough") | a part per state, the doing and blocked counts as a mark and a number, the words in the tooltip (§7) |
| A folded stack's "+3 stacked" and its chevron after its base's byline | T-1207 (2026-12-08, Co) | the base's kind tile counts the stack on its corner and toggles it, on in gray while open (§6) |
| The hairline at a pinned header's foot | T-1233 (2026-12-08, Co) | a line across the sky under the header: the band ends where what scrolls under it goes (§4) |
| The hairline after a group's label (Pull Requests, Files' Archived) | T-1245 (2026-12-09, Co) | a line beside the label read as a third rule between the rows' lines; the label alone starts the group (§6) |

**Retired names**: words the docs, the skills and `hq help` no longer use, each with what took its place. `tools/docs-lint.sh` reads this table and fails on any of them outside this file.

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
| `StackToggle` | `StackTile`: the base's kind tile (T-1207) |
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
| `ladybug` | the walrus, in its place among the animals (T-1293) |
| `crab` | the capybara, in its place among the animals (T-1293) |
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
