# Release notes

## v23.2 · 2026-12-10 · Light or Dark, and scroll bars that stay out of the way

- Settings › Appearance: a new Appearance pop-up, System (as macOS is set), Light or Dark, for the whole app, in every theme.
- Windows, popovers and pickers: every scroll bar is the thin one that floats over the content, whatever the scroll bar setting, so nothing moves when one shows. Roles' sits at the window's right edge, as a task's does.
- Reminders: a short list shows whole, with no scroll bar.
- Pull requests and Files: no line above the card's foot line ("4 drafts · Show…"); lines only between rows.

## v23.1 · 2026-12-10 · Every face wears a gadget

- Faces: every animal now wears a gadget, and new ones join them in every theme: neon shades, a glowing visor and a sweatband; an astronaut helmet and alien antennae; a developer's `</>` cap and a mouse pointer. The pirate hat now reads as one, the beret is a tilted soft disc, the flower is bright at every size, and every hat is as wide as the head it sits on. A face is sized and centered with its gadget, so a top hat, a wizard's or a chef's hat is never cut by the tile. A session's animal and background stay; its gadget may change once.
- Faces: the walrus and the capybara take the ladybug's and the crab's places.
- Faces: every animal sits centered top to bottom in its tile; the toucan, elephant and octopus no longer sit low, the hippo and turtle no longer high. The hippo and frog wear their hats on their eyes, the hippo's no longer painted over its hat; the hippo's bow tie and scarf sit at its chin; the unicorn's horn shows over a crown.
- Task list: a task with subtasks sits 8 pt from the cards around it, as every other card does, no longer 16.
- Sessions: a working session with an unread ping says "Working" in blue, as its ring does, no longer in orange.

## v23 · 2026-12-10 · The task list: one height, progress everywhere, time in status (plugin 23)

- Task list: every top-level task is one 58 pt header, story or not, open, folded or blocked. Its status, PRs, time and chevron sit on the middle of the header; the first line holds its key and title, the second, from under the key, its progress, how many are doing and blocked, its own blocked reason, then its project and tags, up to the PRs.
- Progress: every task with subtasks, at any level, shows a bar with one part per state (done, doing, blocked, the rest), each as wide as its count, a small gap between them; a top-level task shows a longer one. The words are in its tooltip. A task never counts itself. Under an active task the backlog stays apart, in the tooltip; in a backlog story everything counts.
- Blocked: a parent shows how many tasks under it are blocked themselves ("⊖ 2"), and a header how many are doing ("◐ 3"). A click on the blocked count lists them with their reason; a pick selects it and opens its parents.
- Time in status: under the pointer or selected, a task shows how long it has been in its status on a quiet pill, "12m", "5h", "3d", "2w", a day being 24 hours, the pills lined up. Its tooltip says since when, and when the task was made. Every task now has a date for its status: at the first launch, older tasks take their last move from HQ's log, else the day they were made; a status changed in Obsidian takes the time its note was saved.
- Less at rest: PRs and the chevron of a task with subtasks always show. Files, pages, Slack, the description button, a story's filter and the time fade in under the pointer or on the selected task, over the end of its title and chips, never over its progress, blocked count or PRs, so nothing moves and nothing that tells its story hides. A task with no subtasks keeps no room for a progress. A selected story, or a task with subtasks, rings and tints its whole card, its subtasks too, not its header alone.
- Pull requests: an open stack's line joins its PRs' icons in the gaps between them, never across one. A folded stack's base no longer says "+3 stacked": its icon counts the PRs stacked on it on its corner, and a click on the icon opens the stack or folds it (→ and ← still do); open, the icon and its count turn dark gray.
- Pull requests: Dismiss works on every PR you wrote or review, in every group, Waiting on others and drafts too, from its row, its window and a task's chip; Bring Back ends it. A reply keeps Mark as Read. A PR with a reminder to come now waits under its own Snoozed, its pill saying until when ("Until Tomorrow 9:00"), and the foot line says "1 snoozed · Show" beside "2 dismissed · Show". A dismissal is a snooze with no end: either comes back when the PR changes for you, and Bring Back on a snoozed PR deletes its reminder.
- Pull requests: Remind Me… on a PR is now Snooze ▸, on its row, a task's chip and its window's header: In 1 Hour, This Evening, Tomorrow, Next Week, or Custom… for the reminder sheet. A pick snoozes it at once, with no sheet; snoozed again, it moves to the new time. A snooze stays out of the Reminders popover until it's due, and then shows as a due reminder.
- Synthwave: a theme in Settings › Appearance. The page turns a night violet (a lilac paper in light mode) under Outrun's sky: violet, magenta and cyan while calm, a sunset while something needs you, with a CRT's scanlines (the default) or film grain through its light (Settings › Appearance › Texture). Its status colors, label colors and card lights are neons of their own, a cyan for work in motion, and all still read as clearly as Slate's. Its accent is a hot magenta of its own in place of your Mac's: the selection's ring and tint, links, unread and done dots, new-comment counts, drop targets, switches and a window's main button; pop-ups, segmented choices and buttons keep the text color. Its text is in Geist and its numbers, keys and code in JetBrains Mono, at the sizes and line heights of the system font, so nothing moves when you switch; text fields too, their placeholders included. Sessions' faces sit on its neon tiles and wear its colors, each keeping its animal or person. Slate stays the default, in the system font.
- Numbers are in the mono face wherever they show: a PR's number in its byline and on a task's chips, keys, times and dates, counts on headers, buttons, badges and pills, a session's time and context. Inside a line of words only the number is mono, on the same baseline.
- An open team's row: its name a step smaller, room for its chips; its capsule shows only its glyph and time, the whole state in its tooltip; its role chip shortens to its first letter before the model chip goes.
- Buttons in windows, in every theme: a push button (Start Review Session…, Cancel, Settings') is the text color on its plate; a group's action (Link…, Edit, Block…, After…) quiet text with a plate under the pointer; a window header's main button (Open on GitHub, Save…) as tall as the controls beside it.
- Fixed: a PR approved by someone who commented afterwards read "Approved" with no name; it names who approved, and your own approval still reads "Approved by you" after a comment.
- Fixed: a task window's tag + sat above the chips' line and the line jumped when it opened its field; New Project… too.
- Fixed: a /effort typed in a session showed on its card only after its next reply; it shows at once.
- Fixed: a ping from a session HQ doesn't know, in who waits, did nothing on a click; a click on its face or its banner reads it.
- Fixed: a Worker changing a task its Leader holds was told on every command that it wasn't its task.
- Fixed: a PR numbered over 999 showed a thousands gap in a stacked PR's byline ("on #5 849") and in a few menus, under a locale that groups digits.
- Fixed: Synthwave's film grain only faded the sky. Its grains now go lighter and darker than the light, about as strong as the scanlines, and the sky stays as bright.
- Fixed: a task's card that came back into view, after a scroll or a search, could miss a link, PR or face just changed until something else changed.
- Fixed: after a relaunch a task could read another age: "59m" turned "1h", and a task in its status since it was made lost "since it was created" for a second line. New notes keep the minute they were made.
- Fixed: resuming a session whose parent had closed came back hidden, its team card folded; Resume now opens the team it sits in.

## v22 · 2026-12-05 · v22 rework, the end: parts as one, the model by lifetime (plugin 22)

- Task list: every row says how long its task has been in its status ("4d", then "5w", "2mo", "1y"), its tooltip saying since when ("Backlog since Mon 30 Nov"; a todo or backlog task from before reads from the day it was made, "Created …"), and a task window says it in words. A story's open tray is painted as a card, and selecting a task tints or fades no other card.
- Pull requests: a PR with a reminder still to come waits under Dismissed, with its alarm and its pill in gray, your own PRs too, and goes back to its group when the reminder is due. Every pill under Dismissed is gray.
- Rows: pull request and file rows hover and select as task rows do (10 pt corners, gray while another section has the keyboard). Archive, Closed Sessions and Quick Open share one search field and one "no match" line. Link…, Blocked By, After and Link to Task share one list, which keeps its highlighted row in view.
- Item windows: every item window has one Links group: its links, then Link… to add one. A PR's window shows its row's pill. A plain double-click edits a note. Pings and reminders link T-12 and [[Note]]. Leaving a note's or a role's editor saves, as a description does. Escape in a task window's title ends the edit and keeps the window; a second Escape closes it. A session window's Made and linked rows have their right-click menu.
- Sessions: Closed Sessions' rows select on a click and open on a double-click, as a team's rows do, and say "Ended · 2h". A PR row with no session shows the gray avatar, and a click on it offers Start Review Session…. A task chip dropped on a session card links the task. Start a Session's Parent and History pickers step team members in, and Parent keeps a closed leader above its running members; Cancel and Escape go back to the window it was opened from.
- Notes: a table follows View › Zoom, a code block in a description is selectable text, ==highlight== shows in a table cell, and an image that can't be found isn't searched for again for a minute.
- Quick Open: ⌘Return on Search the Archive opens the Archive with what you typed.
- Settings: Open at login reads back what macOS decided, and says when macOS waits for your yes in Login Items. A project name typed in Settings › Projects is kept when you leave the field. The setup sheet says Update for an older plugin. The Files card's count leaves out hidden projects.
- For sessions (`hq`): any session may change any task or reminder: one that isn't its own changes all the same, and `hq` adds a note naming who works on it and how to put it back (`--not-mine` is gone, accepted and ignored for one release). `hq ls files` and `hq ls artifacts` take --search. A mistyped option names the one meant (task add --add-tag: did you mean --tag?), and a retired command names the one that does it now. Against an older running HQ, `hq` prints its JSON and says to restart HQ, never nothing.
- Under the hood: preferences are one saved value (v21's are read once, and kept for a rollback); what HQ holds for running sessions, the open vault and the menus each live apart from the model; caches and the task list follow what they read, and a session's events read the sessions in place, never a copy of each, so busy sessions cost the main thread less than half what they did; one transcript reader reads each transcript once, from where it stopped. The window opens with its tasks in about 0.4 s, and every launch writes its steps to launch.log. An exception AppKit catches goes with its stack to exceptions.log, and HQ goes on.
- Fixes: Escape closes a description's T- list (it opened again at once), and ticking a checkbox right after a T- word opens no list; a past time reads "20 minutes ago" again, never "in 20 minutes" (an item window's links, a file's window, Quick Open's closed sessions, Settings); a closed editor's Undo steps no longer outlive it (a crash in Undo); a light and dark switch redraws a story's filter and description buttons; a vault made again at the same place gets the shipped roles; what HQ held for a session goes however the session leaves.

## v21.5 · 2026-12-04 · v22 rework, part three: the list as one table, one undo, storage off the main thread (plugin 21.5)

- Task list: a change lands at once and its motion is drawn on top: rows that move slide, a new row fades in, a deleted one fades out and the gap closes. Rows no longer land low after a change, nor show another task's card until the list redraws. A move by keys and a drop still land without motion. ⌘I in a subtask's title inside a task's window opens it, as on its row.
- Cards: a story with subtasks, folded or open, sits on the page's color, so the light at the top and bottom of the window no longer shows through it.
- Sessions: while you drag a session card, the grid holds still until the drag ends, as the task list does. Start a Session and Roles read Claude Code's default model and effort in the background, kept current, instead of reading its settings as they open.
- Undo: undoing a project's rename, merge or delete keeps the sessions and reminders made since. Undoing a session's move, rename, new face or link, or a reminder's Done, Later or edit, puts back only what it changed.
- Descriptions and notes: the editor opens at its text's height, with no scroll bar while the text fits. The editor and the viewer read Markdown alike: a code block closes only on its own fence, so a "~~~" or "``` swift" line inside one stays code; a quoted task ticks and shows as one; a box with no words is plain text.
- Notes: writing a key into a note keeps its byte-order mark, its front matter's fences as typed and its Windows line ends.
- First lines: a GitHub comment's first line is its first line with words, and a [[T-12|label]] link reads as its label.
- For sessions (`hq`): an argument or command the running HQ doesn't know is refused with "restart HQ" (the version warning is gone). A negative --limit or --offset, `task add --status review` and `task move review` are refused. A session id prefix needs 6 characters. `session edit --name` on a working session renames it in HQ at once and types /rename at its next prompt. `session show` and `ctx --session` take a name, and their not-found error lists the open sessions. `project show|hide|only|delete --yes` print a line per project. `role show --json` drops `printed`. A request HQ took is never sent twice. `hook` leaves the help overview.
- Under the hood: sessions, artifacts, read marks, reminders, GitHub and Slack are JSON files saved off the main thread (876 KB in place of a 5 MB database). At its first launch HQ imports them from the old store once, and leaves the old store in place. Every edit of a task, file, artifact, session or reminder goes through one undo pipeline. The task list is a flat table whose rows and fold come from the model, and it shares its drag, menu and drop rules with the session grid. Each `hq` command returns its own text. The tests are 14.5k lines, from 16.6k.
- Fixes: after a zoom while the task list had the keyboard, a click on a session card gives the Session menu its ⇧ arrows back, so ⇧↑ moves the card, never a task. Going back to a question in the answer form, where text was typed in Type something and then an option was picked, keeps the option.

## v21.4 · 2026-12-04 · v22 rework, part two: one seam to the outside, one card and chip (plugin 21.4)

- Cards: a glowing card's edge and wash are the design's (35% edge, 8% wash). Frosted cards have no contact shadow, in the sessions grid as in the task list. Done and faded task cards sit on the page's color, never on the sky.
- Chips: label, project, role, fact and blocker chips are the task list's chip: regular weight and a 12 pt mark.
- Faces: people wear the animals' hats (the crown's gold rim, a shorter party hat). The otter's color is its fur's, so it stands on a deep pink.
- Sessions: a session that compacts keeps its state instead of coming back Idle. A transcript interrupt without a time no longer idles a new turn. Changing a session's model, effort or role shows the Ghostty banner when Ghostty fails, as every other terminal action does.
- Tasks: a status typed in a title (#done, #doing) follows the same rules as any other status change: done unblocks, doing takes a backlog parent to todo.
- Pull requests: a commit status named for a review ("team-review", "require-code-review") is left out of a PR's checks: the PR's review status already shows it. A PR's window says what its row says (Waiting for you, Dismissed). Your own PR that also asks for your review (a team's request) is a review everywhere: "Review asked", and Dismiss shows only while it waits.
- Web pages: GitHub's sign-in, SSO included, stays in HQ's view whatever host it goes through, and the line above the page says to sign in until GitHub's page shows. On an artifact, a link to another site opens in the browser instead of leaving the artifact.
- Settings › Projects › Add repository reads a URL, owner/name.git and git@github.com:owner/name alike.
- Under the hood: every Ghostty call, alert, banner, process, link and file HQ opens goes through one place, and test runs record them instead (the app asks "am I in a test" 13 times, from 76). HQKit holds the task and PR rules with their tests and reads no disk; the reads have a library of their own. Preferences are typed keys with their defaults in one file. One web view serves GitHub and artifacts, one runner every process HQ waits for. GitHub's and diagrams' lines go to HQ's logs.
- Fixes: diagrams, note images and formatted lines are kept in capped caches, so memory no longer grows with use. The editor's T- and [[ list opens only while the editor has the keyboard. HQ's alerts never hold back Quit and show their tooltips while HQ is behind. `hq remind --at` reads its time against the clock it's given. Test copies never take your keyboard or draw over your windows.

## v21.3 · 2026-12-04 · v22 rework, part one: checks to trust, dead code out (plugin 21.3)

- Spacing: every gap is on the 4-point scale. Rows sit 8 pt inside their card with 8 pt corners; header and window buttons are 8 pt apart. Chips and counts keep their width, so a full card shows what it did.
- Find in a web page takes its highlight's repaint off only once WebKit has drawn, so no old mark stays painted.
- A description's editor no longer shows a scroll bar for half a point of text.
- `hq`: names retired for releases are refused with `hq help` (`notify`, `notification`, `link`, `show`, `tag`, `task ls`, `remind --important` and other old flags), `hq help --all` prints every command's help at once, and the hq skill is a third shorter, so new sessions read less at start.
- Settings › Keys no longer lists the removed notification center's keys.
- Under the hood: about 1,000 lines fewer in the app. The finished migrations (v9 reviews, v16 one list, v19 notifications) and the code only they kept, the dead multi-face stack, and all VoiceOver code are gone. The checks judge more and lie less: one shared reset with a leak check between groups and pages, lookups that fail by name, 13 checks that now judge in the background, test copies writing their results, one lint table, and the gate rebuilds from scratch after a stored field changes.
- Fixes: a reminder keeps its project across launches; a pinged session's face on a PR row shows its badge.

## v21.2 · 2026-12-03 · Dismissed and archived fold on the foot (plugin 21.2)

- Pull Requests: the PRs you dismissed fold on their own line at the card's foot, "N dismissed" with Show, out of Drafts and Waiting on others, until they change.
- Files and Artifacts: those whose tasks are all archived fold into each card's foot, "N archived" with Show, instead of being found only by a search.
- A description's editor holds its whole text: an empty last line stays in the box wherever the caret is, and the box shrinks as lines go.
- `hq session clear` prints the id the session goes on under, and its old id still names it for edit, close, clear and link; `resume` and `--history` keep the conversation before /clear.
- Under the hood: HQ's checks run in about 70 s instead of 100, with a quarter fewer snapshots; every SwiftUI part hosted in a row or card goes through one piece, which also redraws it at a new zoom.

## v21.1 · 2026-12-03 · One color system, questions survive a restart (plugin 21.1)

- Colors: HQ has its own palette, Slate: cool blue-gray neutrals, one color per meaning (orange waits on you, green finished well, red broke, violet merged, your accent for selection, links and work in motion) and one recipe for every tint, readable in light, dark and Increase Contrast. Tags and projects in a status color moved to the nearest tag color; purple stays one.
- A control that is on is gray, as macOS draws it behind another app: a section's toggles, the Projects button while some are hidden, a story's toggles. A pinned file or artifact's pin is gray too. Every window's main button is the system's own.
- A permission waiting while HQ quits or restarts is answered from the HQ that comes back: its hook waits for it, up to 10 minutes, and the terminal keeps its dialog. A question or plan held across a restart shows as a question or a plan, not as a permission.
- A permission offers what the terminal offers: Always Allow whenever Claude Code suggests one, folders included, with a line saying what it allows; Allow, Switch to Auto Mode, unless the session is in auto mode already.
- A face focuses its session's terminal, even while HQ holds its question; a click on the state capsule ("Asks · 2m") opens the window on its form.
- Tasks: a story is one card, its own row bare at its top and its subtasks' cards indented inside, as a subtask's subtasks are; folded, a single card.
- Find in a page scrolls to its match, and a longer word never leaves an old mark painted.
- Artifacts a session publishes through the artifacts connector show in Files and Artifacts again (four missing ones are back), and linking an artifact's link to a task links the artifact.
- Tooltips show while HQ is behind another app: a failed PR's checks glyph names the failing checks from Ghostty.
- A new session's command is typed once its shell is ready, in the tab HQ opened, never in an older tab's terminal.
- `hq task tick|edit|link|block --not-mine` says when the session still isn't on the task, and how to take it.
- Fixes: a section's header no longer shows the one before it under the toolbar as it hands over; an open team floats over the sections below again; a page whose web process quits loads again; the 30 s clock no longer redraws every task row; HQ stays awake while a session works, so its commands answer with the screen locked, and a napped HQ is no longer logged as a stall.

## v21 · 2026-12-03 · Answers from HQ (plugin 21)

- A session's question, plan or permission is answered from its window in HQ, drawn as markdown (tables, code, mermaid diagrams): a tab per question with Review and Send Answers, each option's description and preview, several choices, Type something, a note; a plan approved, approved with edits asked first, or sent back with feedback; Allow, Always Allow, or Deny with a reason. The terminal still shows it; the first answer wins. Sessions started before this HQ are answered in their terminal, and their window says so.
- A waiting session's face, on its card, in the toolbar or a banner, opens its window on the question.
- Close, Restart, Clear, Rename and the model or role type into a terminal only when the Claude there is that card's session; otherwise HQ types nothing and offers Focus.
- In the form, Escape steps back: out of a field, then to the previous question; only on the first does it close the window, the question still waiting. Type something is a choice of its own.
- Markdown: a GitHub reference such as `owner/repo#43` is a link to its pull request or issue, as a task key is to its task.
- A working session's ring turns, as running checks do; a section's header no longer shows under the toolbar as the next one arrives.
- Fixes: Quit and Restart HQ work with a window open; a tool call no longer stores its session each time (CPU with sessions at work back to under 1 %).

## v20.3 · 2026-12-02 · Stacks fold, one-line stories, counts on the bar (plugin 20.3)

- A session card's state and time are one capsule, "Asks · 11m", as its window draws it; the time goes first when the name needs the room, and stays in the tooltip.
- The page's top: the day's summary line and the date are gone, and so is the page's scroll bar; the section bar counts what waits on you in orange, Sessions for who waits, Pull Requests for what to review, fix or merge.
- Pull Requests: a stack folds to its base's row, "+3 stacked" (a click or → opens it); a stacked PR that needs you also shows in its own group, "on #80". The To do line and the filter pop-up are gone: "4 waiting on others · Show" at the card's foot, as drafts. Your approved PRs stay in Merge while their checks run. Under 900 pt a row's date and task key move into its byline. A search shows each group's first five matches, then Show N More, as at rest.
- Tasks: an open story's card is one line, title first; its progress line shows only folded or filtered, in the status glyph's tooltip otherwise. Every story card has the same padding on its four sides. On a narrow window a card's tags, then its project, hide before its title is cut; its tooltip names them.
- Quick Open: a Top Hit, then three per kind, whole words before scattered letters ("retry" no longer finds "registry" first); Show All under a kind's header or Tab; closed sessions in a group of their own, Resume on ⌘Return, which works from the field again.
- Files and Artifacts each take their own height.
- Fixes: rows that land off their place after a change are put back, and the log says what change it was; a dropped task's row view no longer stays below the list; search keystrokes got faster (a date formatter per row); Closed Sessions no longer re-sorts every session at each clock tick, which froze the page for seconds on a busy Mac; the outline no longer redraws its header while the window lays it out, which could crash HQ.

## v20.2 · 2026-12-02 · Days in doing, dates in a column (plugin 20.2)

- A doing top-level task shows how long it has been doing, "3d" at the end of its card's line, "Doing since Mon 30 Nov" under the pointer; nothing on its first day. HQ keeps the date in the note's `doing:` key, set when the task moves to doing, in HQ or through `hq`.
- Pull Requests under Active shows your PRs that wait for a review, in a gray Waiting for Review group after Merge; the reviews you gave stay under All. A review someone else approved that still asks for yours stays in Review, "Waiting for you"; who approved it is in its tooltip.
- A PR's state is one mark wherever it shows: on a task's PR chip, its checks while they run or failed, else its review as a seal (gray waiting, orange waiting for you, green approved, red changes requested); the same seal starts each pill in Pull Requests. Hovering either gives the checks and the review in words. A pill with changes requested says just "Changes requested".
- A status that stands for a review, failing until someone reviews, is left out of a PR's checks, as one pending until then is: the PR's review status already says it.
- Sessions link themselves to a PR: `hq session new … --pr <url>` (in the PR repo's clone, as Start Review Session), `hq session link <url>` and `hq session unlink <url>`.
- Dates leave the bylines: PR, file and artifact rows show "9m", "3h" or "2d" in one column, the same place in each card; the full date and what it is under the pointer ("Review asked Mon 30 Nov at 14:02").
- The plugin has HQ's version, and `./build.sh` updates it when it differs, or reinstalls it when its files changed under the same version; Settings › Claude says which version is installed when it isn't HQ's.
- Fixes: an open team card at the grid's end takes its clicks whatever the sections' order; a new session's model chip never reads the effort alone ("M"); the conversation before a /clear no longer shows beside its session in Closed Sessions (its search still finds it); `hq ls prs` lists what the page does; the build has no warning, and the gate fails on one.

## v20.1 · 2026-12-02 · Reminders like pings (plugin 0.14.1)

- Every reminder is equal: Important is gone. Each one that comes due gives a banner with Done and In 1 Hour, and turns the Reminders button orange with its count. Due reminders no longer show among who waits in the toolbar; HQ's mark in the menu bar counts both, its tooltip says which ("2 need you, 1 reminder due"), and it blinks only while a session asks you something, until you answer or look. `hq remind --important` is accepted and ignored (plugin 0.14.1).
- Editing a reminder in the popover is lighter: the row itself turns into a one-line field with its time; Return or a click anywhere else saves, Escape cancels. A click selects nothing, a double-click edits. The popover's scroll bar sits at its right edge.
- Banners say who and what: a session's name for its wait or ping, "Reminder", or the PR's title for a review asked, with the session's face, the reminder tile or the PR's state tile on the right.
- The toolbar reads New, Projects, Reminders, each on its own glass. The Projects button keeps its glyph in place: "3" in a small accent capsule while several projects show, the project's name while one does. While one project shows alone, the tasks, reminders, files and sessions you create start in it.
- Settings › Appearance › Sections: drag the page's sections into the order you like, Reset to Default. The section bar, Tab and View's Show and Hide follow it.
- ⌘F finds text in artifacts too (claude.ai draws them in a frame of their own) and in a file's window, and its bar now floats as a glass capsule at the foot of the page.
- Fixes: Escape in New Project…, a tag being added or a Blocked reason drops what you typed instead of saving it; the Delete Project sheet counts reminders; a click on an empty part of the page reaches the page.

## v20 · 2026-12-02 · Less noise, your projects (plugin 0.14.0)

- No more notification center: each thing goes to what it's about. Reminders take the bell's place in the toolbar, a popover with Due, Upcoming and a field to add one (⌘J); a due important one joins who waits, with a banner. Sessions that wait on you show in who waits and the Dock and menu bar counts, which count only them; a newly asked review keeps its banner. Mentions and replies on your PRs show in a Replies group at the top of Pull Requests until read, and reading them on github.com clears them. Sessions ping you with `hq ping`; plain `hq notify` is refused, `hq notify --important` stays one more release (plugin 0.14.0).
- Projects: a Projects button in the toolbar opens a popover with a check per project, Show All and Only. A click shows or hides one and leaves it open. Hidden means hidden across the page, Quick Open, banners and who waits; only its line in the popover says "2 need you". Settings › Projects gives each project its folders and repos, rename and delete into another; a team follows its top session's project.
- Faces are animal heads by default: 50 animals and 20 props, sized by one rule (Settings › Appearance › Faces: Animals or People). Each session keeps its seed.
- Pull Requests is one inbox by what to do: Review, Fix, Merge, and Waiting on Others under All only; drafts fold into one line. Checks are one glyph, spinning while they run; hovering a failed one lists each failing workflow and job.
- Every icon is Phosphor's, bold; section titles share one neutral tile, color stays for state. Task keys are a quiet pill.
- The page: Sessions first, then Pull Requests, Tasks, Files and Artifacts. Session cards are narrower, two to three in a row on a half screen. A top-level task with no subtasks is a one-line card; stories sit closer together. An empty section is its header line alone. Files and Artifacts rows have no kind icon.
- ⌘F finds text in every web page HQ shows: PRs, issues, artifacts and links, with n of m, ⌘G and ⇧⌘G.
- "+N" on a card always shows its menu, and a pick opens the item in HQ, as a chip's click does.
- Rename… in a session's menu, and `hq session edit --name`; `hq task move T-n --before T-m` (`--after`, `--first`, `--last`) places a task among its siblings (plugin 0.14.0).
- Faster: a session's update redraws only what it changed (a third of the stall it was), resizing redraws the cards once instead of every step, and GitHub's sync downloads a fifth of what it did with a check for changes every 30 s.
- Fixes: a session start whose command got lost under load gets it typed again before Didn't start; HQ no longer freezes while projects are hidden; Later cards stay inside the page; Escape in a field leaves the task window open; a title or block reason takes no line break; Move Under from a session drop works.

## v19.3 · 2026-11-25 · Quieter pull requests (plugin 0.13.5)

- Dismiss works on your own PRs: it takes one out of Yours until it changes (a new commit, or a review or comment by someone else). Yours has a filter pop-up, as Reviews does: Not Dismissed, or All to see them again, with Bring Back. View › Yours does the same.
- A PR waiting on a check that stands for a review no longer reads "Checks running" until someone reviews: that check stands for the review, which the PR's status already shows.
- Fixes: `hq task edit` and `hq file write` refuse an empty `--body` instead of wiping a section or the whole text; `--clear` takes a section out, or empties the text, on purpose (plugin 0.13.5).

## v19.2 · 2026-11-25 · Deleted stays deleted

- Fixes: a deleted task no longer comes back. macOS lets HQ move a note to the Trash only once HQ has written it, and notes iCloud downloaded again or another app created had never been: their delete failed without a word, and the task reappeared at the next read. HQ now writes such a note again and deletes it. Tasks, files, roles and archived stories alike.
- A delete that still fails keeps its item and says why in an alert, and `hq task|file|role delete` fail with the reason instead of reporting a delete that didn't happen.

## v19.1 · 2026-11-24 · Light and sky

- Settings › Appearance, a new tab: the sky (None, Top, or Top and Bottom, which also lights the window's foot), the light of a card that needs you, the light of one that works, lit cards (a rim along their top edge, a softer, deeper shadow), frosted cards and richer marks (glossy tiles, progress bars lit from above). Each is a switch with a strength in 5% steps; the defaults are the ones picked while trying them.
- A card that needs you lights up from its face's side and glows, red when it failed; a card whose session or team works takes the accent the same way.
- Fixes: the page's sky follows the day again: it kept the mood it first drew, warm while only a pinned header turned calm; the toolbar no longer shows a lighter band over the sky at the top of the page.

## v19 · 2026-11-24 · Less to wade through (plugin 0.13.4)

- New tasks go first in Tasks, and a story brought back from the Archive too. The New Task card at the end of the list is gone: + in the Tasks header, or N with nothing selected, opens New Task…, whose title now suggests your #tags as you type.
- A task's window has a Blocked row: Block… and Blocked By… when it's free; once blocked, the reason edits in place, × unblocks, and each blocking task is a chip with ×. Edit Reason… is in the task's menu and the Task menu.
- Closed Sessions has a search field (names, tasks, roles, folders) and folds each team under its top session, "29 closed sessions", open or closed; an open one offers Focus.
- Clear Conversation in a session's menu and the Session menu types /clear at its prompt: same card, empty context. Leaders get `hq session clear` (plugin 0.13.4), and the shipped Leader and Worker roles keep Workers cheap: closed once done, a fresh one per task.
- Pull request cards show five rows at rest, a long stack cut at the fifth with its line running on to Show N More.
- Files and artifacts whose tasks are all archived or deleted leave their cards; search, their tasks and Unarchive still find them. Pinned ones stay.
- Fixes: a task worked on before and after a /clear lists its session once, and the tasks that listed it twice are repaired; the last line of First message, or any text box in a form, is never cut under the buttons; a task's window no longer grows wider than itself on a half screen.

## v18.6 · 2026-11-20 · The focus stays put

- With several tasks selected, the focus no longer jumps: leaving Tasks and coming back, or a session or the vault moving one of the selected tasks, keeps it on the task you were on, so X acts on that one.

## v18.5 · 2026-11-20 · One ring per task

- With several tasks selected, each has one ring: the one the keys act on keeps the full ring, the others a thinner, lighter one. A task the focus is on but not selected gets a faint fill. One task selected looks as before.
- Bring Back on a dismissed review (its right-click menu, its window's ⋯, its chip on a task) puts it back in Waiting for You and Needs You.

## v18.4 · 2026-11-20 · Every wait reaches you (plugin 0.13.3)

- Sessions that wait on you end their turn with a question or a ping, never with text alone: work to check, a PR to review or merge, an app to restart, something to try, a screen to unlock. A plain update only for news that needs nothing from you (plugin 0.13.3: new sessions get it).
- HQ logs each banner it shows or skips, and why, and what read each ping, in notices.log.

## v18.3 · 2026-11-20 · ⌘K types at once

- The first ⌘K after launch puts the cursor in Quick Open's search field, as later ones do; the Archive's search field the same.

## v18.2 · 2026-11-20 · Clicks you can see

- Every small control a click acts on lights up under the pointer: faces, status glyphs, keys, project and blocker chips, link icons, chevrons, header and notification buttons, Focus. It deepens while pressed. A task card itself no longer changes under the pointer: only the control does.
- A session's ping is read once you focus its terminal in Ghostty, its window and tab, so its face leaves the toolbar.
- A double-click on a role's name or line in Roles edits it with the keyboard in the field; the same fix for every field that takes the keyboard when it shows.
- An edit in a description keeps the keyboard until you type or click, instead of for 0.15 s.
- The outline no longer logs a defect for a fraction of a point of rounding.
- For HQ's own checks: test clicks no longer get lost one time in three, tests never touch your clipboard and never ask macOS for a permission.

## v18.1 · 2026-11-20 · Several tasks, stacks and lists that scroll

- Select several tasks: ⌘-click adds or removes one, ⇧-click selects a range, X adds or removes the focused task while the arrows move the focus (a second ring shows it). Status, project, Archive, Delete, ⌘C and dragging act on all of them, with one Undo; Return, Space and Start Session act on the focused one; a click or Escape goes back to one task.
- Stacked pull requests sit together in Reviews and Yours: the base on top, a line joining them, "on #80" on each PR built on another.
- Show N More opens a card to 20 rows at most; past that, the card scrolls inside with a thin scroll bar, the card beside it as tall.
- A section header pinned under the toolbar slims down and joins the toolbar as one band, with one line under it.
- The menu bar's Session menu has Model ▸, Effort ▸ and Role ▸, as a session's right-click menu does.

## v18 · 2026-11-20 · What needs you reaches you (plugin 0.13.2)

- The toolbar shows who waits on you, after the bell and New: the faces of sessions that ask, want a permission or have a plan ready, your pings and due important reminders, newest first, three then "+2". A badge says what each waits for; a click focuses its terminal in Ghostty (a reminder opens the notification center on it).
- Banners, with their sound, for everything that needs you, also while HQ is in front, and for each new review asked of you; none while you're looking at that session's terminal in Ghostty.
- A banner opens what it's about: a session's terminal, a review's pull request, else the notification center on its row.
- "Wants permission", "Asks a question" and "Plan ready" end within seconds of your answer in the terminal, also while an approved command runs for minutes.
- Dismiss on a review takes it out of Reviews' Waiting for You and its orange too ("Dismissed"); a new review request or a new commit brings it back.
- Role ▸ in a session's menu (and its window's ⋯), beside Model ▸ and Effort ▸, at its prompt: changes its role and tells the session in its terminal; its model and effort stay.
- Sessions that need you now ask with a question (AskUserQuestion), so they show in the toolbar (plugin 0.13.2: new sessions get it).

## v17.1 · 2026-11-20 · HQ stays up and quick

- A task's right-click menu and its window's ⋯ have Open in Obsidian again, right after Open, as a file's.
- Copy in a pull request's or an artifact's window header copies its link, as Copy Link does; a task, a session and a file still copy their line.
- HQ no longer quits on its own: when it was busy for over a second, a session's hook gave up waiting, and HQ died writing its late answer (a session's next `hq` then reopened it).
- HQ reads sessions' transcripts and saves its sessions off the main thread: with many sessions working, clicks no longer stall, and a banner click opens the notification center at once.
- When HQ does stall over 2 s, it writes what its main thread was doing to `~/Library/Logs/HQ/hangs.log`, and a banner click logs its timing in `window.log`.
- Two quick clicks on a checkbox in a description tick it twice and no longer open the editor; the same for a code block's Copy, a callout's title, an embedded note, Expand and Widen.
- A notification's actions, under the pointer, sit at the same place on every card.
- For HQ's own checks: the gate is back under two minutes (snapshots capture their own window).

## v17 · 2026-11-18 · Menus and headers that match

- Every right-click menu is redone, the same for each kind of item: at most four groups (open or start · set · view, remind, copy · remove), submenus named by what they set (Status ▸, Project ▸, Links ▸, Show ▸, Team ▸), one word per action. A window's ⋯ is exactly its item's right-click menu.
- Every window's header has the same order (icons, one main action, ⋯ at the far right), with every control the same height and all glass. Randomize Face is a dice button in a session's window; Copy Link, Delete, Open in Obsidian and Close Session moved into ⋯.
- Dismiss replaces Mark Reviewed: it takes a review request out of Needs You until your review is asked again, while its row in Reviews still waits; Next Review only moves on.
- A section's header stays at the top of the page while you scroll through it, its search and buttons at hand; the next section's header pushes it away as it arrives.
- Markdown breathes a little more everywhere: more room between blocks, list items and a paragraph's lines, the same in the editor. The editor shows every blank line: the first between two blocks is their usual gap, any other, and those at the start or end, a whole line you can put the caret on.
- A window (a task, a note, Roles…) or a form (Start, New Task…) is never bigger than HQ's window: at a bigger zoom on a narrow window it no longer runs off its sides; a form's fields scroll, its title and buttons stay.
- HQ has a real version, from these notes: About HQ and `hq --version` say 17, or 17-unreleased and 17-dev for builds that aren't a release.
- Two quick clicks on a button inside a row (a notification's Show All, a chip, a pin) act on the button twice and no longer open the row too.
- For HQ's own checks: the UI test's timing budgets get half again in the gate, beside the snapshots and the self-test that share the CPU, so a busy machine no longer fails them.

## v16.1 · 2026-11-16 · Archive by hand, links with a hand (plugin 0.13.1)

- Nothing goes to the Archive on its own any more: Task › Archive All Done… (also in the Tasks header's Archive menu, beside Show Archive) archives every story done throughout, after telling you how many; one Undo brings them all back. The Settings delay is gone.
- An archived task's window looks like a task's: the same top lines, the description, its subtasks as cards, Unarchive in the header.
- A link in any markdown text (descriptions, notes, notifications, table cells) shows the pointing hand.
- Modal headers: More is the three dots alone, at the far right.
- The Descriptions toggle and View › Show Descriptions in Tasks are gone: show a description with its card's button or ⇧Return, on several selected rows at once.

## v16 · 2026-11-16 · One list, the Archive, markdown

**Tasks** (plugin 0.13.0)
- One list: the Backlog is a status, at any level, no longer a list of its own. The Tasks header's Backlog and Done toggles show those tasks in place, remembered. A task moved to doing takes the backlog tasks above it to todo. Your vault moved to one list once, with a backup.
- The Archive (⇧⌘A, the Tasks header, Quick Open): a search over archived stories and their tasks, by week and month. Done stories go there after the delay set in Settings › General. Archive with ⌃⌘A, Unarchive from a card, its menu or an archived task's window; Undo puts a story back in place.
- `hq task archive`, `hq task unarchive`, `hq ls tasks --archived` and `--search`; `hq task move` and `add` take backlog.

**Markdown, everywhere the same**
- Every description, note, role, archived task, last message and plan shows and edits markdown the same way: a double-click edits at the spot, the editor in the rendered text's place.
- A note sits on a card, 760 pt wide, its `# Title` in Title 1. Widen in the card's corner, under the pointer, takes it to the window's width; HQ remembers it.
- An editor grows with its text and has no scroll bar of its own: the window's is the only one.
- ⌘B, ⌘I and ⌘K mark the selection in every editor (Format menu); typing a mark over a selection wraps it.
- `[[` completes HQ's files and `T-` tasks; T-12 and `[[links]]` in rendered text open over what's open, with Back.
- Wide tables and diagrams expand to the window: a table sorts, holds its header and copies its rows; a diagram zooms and pans. Diagrams draw in HQ's colors.
- Callouts, images, `![[Note]]` embeds, `==highlight==` and H4 to H6 in the viewer. Notifications show bold, italic, code and links.

**Sessions**
- Restart Session, on a card and in the Session menu, at its prompt: it exits and resumes the session in its terminal with a newer Claude Code, model and effort kept. A notification says when a newer one is installed, with Restart Idle Sessions.
- Reopen All: at launch, the sessions open when HQ quit and gone since are offered at the top of Closed Sessions, back in their places and teams.
- A session started from another session's `hq` opens behind, the front app kept. One that doesn't report in 30 s says Didn't start or Not reporting, with Start Again.

**Fixes**
- ⇧↑ and ⇧↓ pressed quickly land each move at once; a task's text no longer vanishes while rows slide.
- A big note opens and scrolls fast: tables draw only the rows in view, notes are read off the main thread.
- A deleted task's key is never given to a new task.
- ⌃⌘A archives the selected story, or unarchives in the Archive; it no longer opens the Archive.
- With scroll bars shown always, the page's column moves out from under a scroll bar that appears as the page grows.
- One unread notification per session keeps the texts it replaced and says so.
- Logs write in the background, fold repeated lines and stay under 1 MB.

## v15.3.1 · 2026-11-16

- In a task's window, the New Subtask card keeps its gap under a last subtask shown open with its own subtasks: it touched that card.

## v15.3 · 2026-11-16

- ⇧↑ and ⇧↓ move a task on screen at every press. They used to swap it with a sibling the outline hides (a done task under Hide Done, the Backlog's Open filter, a search, a story's filter), so a press could do nothing until the other direction was tried. ⇧→ had the same cause and did nothing under a hidden task: it now indents under the task shown above.
- The status glyph at the top of a task's window takes a click in its middle, not only on its ring. Every glyph that is a button does.
- HQ's folder holds only live data: the old daemon's files, about 90 test preference domains and old build folders went to the Trash (HQ-leftovers-2026-11-16). Test copies now keep their preferences in /tmp.
- For HQ's own checks: the gate builds its test copy file by file and runs in under 80 s after any change (it took 161 s); the perf budgets get half again on a debug build; two flaky UI checks are fixed at their cause, and five gates in a row pass.

## v15.2 · 2026-11-16

- HQ no longer stalls when you come back to it. A file's window and a session's plan read their text in the background and show "Loading the note…" or "Loading the plan…" until it's in, even for a note iCloud moved off the Mac. Saves to notes are written in the background, in order. The check HQ runs each time it comes to the front no longer waits on macOS.
- Pull Requests show "Loading pull requests…" until GitHub first answers, only when HQ has nothing cached yet. Sections with something to show show it at once.
- HQ's store stays small. HQ now prunes the change history it never reads, 10 s after launch and every 6 hours: your store goes from 161 MB to about 1 MB.
- `hq task history` keeps 7 days. Its log is read in the background.
- For HQ's own checks: `tools/io-lint.sh` fails on any disk read on the main thread, and `tools/perf.sh --check` budgets the launch (2 s) and the store's size.

## v15.1 · 2026-11-16

- HQ no longer hangs at launch on a store that saved every session thousands of times. Since 2026-11-13, a save that couldn't read the store stored all sessions again. The next launch loaded the copies, and each save after it stored them again, until the store held 4.5 million rows. Now a save that can't read the store writes nothing, each session is stored once, and launch removes any copies already there, keeping the newest. Each case leaves a line in `~/Library/Logs/HQ/store.log`.

## v15 · 2026-11-13 · Models

**Sessions** (plugin 0.12.0)
- A session card says what it runs on, in a pill after its folder and branch's: "Opus VH · 442k", its model, its effort (L, M, H, VH for very high, Max) and the tokens its context holds. Hover it for the whole of it. Its team rows and its window show the same; a /model or /effort typed in its terminal shows after its next reply.
- Start a Session has Model and Effort, its role's until you pick; with neither, they name Claude Code's own from its settings ("Opus", "High"). A card's menu and the session's window have Model ▸ and Effort ▸: HQ types /model or /effort in its terminal, only while it waits for its next message, and the card keeps what you picked until a later reply says otherwise.
- Roles have a model and an effort (Starts on, in Roles): Leader ships on Opus, very high; Worker on Opus, high. `hq session new --model --effort` and `hq role edit --model --effort`; a session started with a role gets its role's.
- The Worker text asks a Worker to check the ask against the task's goal and to look past the instance; the Leader text starts a Worker for a trivial task on Opus medium.
- A subtask whose session is its parent's shows that face too.

**Notifications**
- Every notification is a card, as a task is: its text in three lines, the button at its end shows all of it; its links on one line, "+3" for the rest. Nothing runs over the next card.

**Pull Requests**
- In a review's window, Next Review marks it reviewed and shows the next PR of the Reviews list, as its filter shows it (Go › Next Review too).
- Show Drafts in the Reviews filter: drafts are hidden by default, from Reviews and Needs You.

**Fixes**
- A review you put Later in Needs You leaves the Reviews list until it comes back, as one with a reminder does.
- Every link and blocking task at the end of a task's card shows the pointing hand, wherever the page has scrolled. A check now sweeps the whole window for any clickable part without it.
- The role window shows its name and line first; its Used by chips wrap without running under the title. The same fix holds every wrapping row of chips.
- A GitHub link HQ hasn't fetched yet reads owner/repo#n, not its whole address.
- With scroll bars shown always (a mouse plugged in), the page's column stays centered and no longer runs under the scroll bar.
- Every sheet and Settings grow with View › Zoom: at 115% Start a Session's top was cut.
- README: install from a clone with `./build.sh --force "install"`.

## v14.2 · 2026-11-12

- HQ opens at once, even when iCloud has moved your notes off the Mac (a full disk makes it do so): it used to read every task note before showing its window, one download at a time, minutes on end. Now nothing waits on a note: iCloud is asked for all the missing ones at once, and they come in as they arrive.
- Until your tasks and files are read, Tasks and Files say they're loading, and how many notes iCloud is still bringing, instead of showing an empty list.

## v14.1 · 2026-11-12

**Stories**
- A task's chevron shows or hides its subtasks again: the three modes are gone.
- A top-level task with subtasks has a filter button, by its chevron: Only Blocked and Doing keeps the tasks that are Blocked or doing, and their parents. A task only blocked by another doesn't show. Remembered per story.

**Pull Requests**
- A review you set a reminder on for later leaves the Reviews list and stays in Needs You.

**Leaders and Workers** (plugin 0.11.1)
- `hq session close` and `hq session resume` for the sessions a session started: a Leader closes a Worker once its task is done and brings it back when needed. `hq ctx` lists closed ones too. Resume from Closed Sessions opens a session in its parent's Ghostty window.
- The Leader and Worker texts ship as HQ's defaults: few tasks with short titles, details in descriptions, links and Blocked kept current, the user asked before tasks are added or removed. The hq skill gives every session the same rules.
- `hq role show --json` gives the role's text alone.

## v14 · 2026-11-11 · Leaders

Sessions start sessions and lead them (T-370). A session another one starts sits under it, and any session can have a role: the text it starts with. A Leader follows a story and keeps it moving; Workers do the work and report to it.

**Teams on the page**
- The grid shows the top-level sessions, every card the same size, two columns from 1060 pt. A card shows its role under its name.
- A team's card shows its sessions as small faces, each with its state (working, needs you, failed, done), "+3" when they don't fit; one that needs you is never hidden. It glows while one of them needs you, red when one failed.
- Its round toggle opens the card itself, a row per session, deeper ones indented, floating over the cards below: nothing on the page moves. One team open at a time; a click outside, Escape, ⌘↑ or the toggle folds it.
- The arrows walk the cards and an open team's rows; ⌘↓ and ⌘↑ show and hide a team's sessions.
- A closed leader stays on the grid, faded, while one of its sessions runs, and leaves with the last one.
- A session's menu: Start Child Session…, Start Session from Its History…, Move Under ▸, Make Root, Close Team (N sessions)….
- Sessions drag as tasks do: between cards or rows a session lands where you let it go; on a card, a menu offers Move Under, Move Above, Move Below, Make Root. The drop ring shows whole.
- ⇧↑ ⇧↓ ⇧→ ⇧← move the selected session: on one column as tasks (Indent, Outdent), on two in the arrow's direction, never under another; a team's rows keep the task keys.
- A team's toggle takes every click, however quick.

**Roles**
- A role is a note in your vault, `hq/roles/<Name>.md`: a color, one line and its text. Leader and Worker ship with HQ; Restore Default brings their text back.
- The masks button on Sessions opens Roles: the list, each role laid out like a file, edited in place (⌘E), New Role, Delete with Undo.
- A session with a role gets its text when it starts, resumes, compacts or clears, after HQ's line saying who started it and how to message it.

**Start a Session**
- Role, Parent and History. A child opens in its parent's Ghostty window. Role starts at the role its siblings have.
- History replaces Fork Session: a new session that starts with another's conversation, and still gets its own role, task and first message.
- A session's window shows its role, who started it and its sessions; the menu bar's Focus ▸ and Closed Sessions keep teams together.

**Sessions' `hq`** (plugin 0.11.0)
- `hq session new --role --parent --beside --history`, `hq session edit --parent`, `hq ls sessions --tree`, `hq ls roles`, `hq role show | new | edit | delete`.
- `hq ctx` says the session's role, who started it, and the sessions it started.
- The skill: sessions you start report to you; a handoff is `--beside`; block a task the moment it waits on someone.

**Fixes** (T-430, T-439)
- Close Session works with text typed in the session: it's cleared, then the session exits.
- "Only Blocked and Doing" (was Only Blocking and Doing) keeps a task's blocked and doing subtasks and their parents, nothing else.
- Cards nested two levels deep keep a margin on the right.
- Each zoom step resizes the whole page at once, and View › Actual Size is on right after a Zoom In.
- A PR or issue link shows its icon before GitHub has sent it; a task window's group of links is "Links".
- A session whose prompt you cancel before it answers goes back to Idle within seconds, instead of Working until the next message.
- A review you set a reminder on for later leaves Reviews and Needs You until the reminder is due.
- HQ reopens where it was, at its size, for each screen setup.
- Open HQ, Notifications and New Task… from the menu bar take you to HQ's desktop when it's on another one.
- A link's long text (a Slack message) is cut in its tooltip, its menu and the task's window.
- Editing a long description no longer makes the page jump: the page scrolls only to keep the caret in view.
- The task list no longer repairs its own frame: each case had its cause fixed, and a new one fails the tests.

**Tests**
- A full check fails past 2 minutes; the perf budgets run beside the tests.

## v13.1 · 2026-11-11

What the full review of v13 found (T-427): nothing you or a session writes is lost, what was wrong is fixed, and the tests run in 90 seconds instead of 13 minutes.

**Your text is safe**
- An editor writes nothing when you didn't type in it, so it never puts back an old description over what a session wrote meanwhile. When you both changed it, the changes on different lines are joined; on the same lines yours is kept, a notification says so, and ⌘Z brings back the other.
- A description you were writing in a task's window is saved in that task when you leave it any way (⌘J, a banner, Back), never in the next task you open.
- ⌘Z puts back only what your edit changed: a status or description a session set since stays.
- HQ never writes over a note it couldn't read (iCloud still downloading it), and a vault it can't list keeps your tasks on the page with a banner, instead of an empty page.
- Its store or its notifications file, unreadable, is moved aside and kept, never replaced by an empty one; a notification a newer HQ wrote costs that row only.
- Quit and Restart HQ save the open editor and the last second's notifications.

**Tasks**
- Selecting a task fades the rest only when it is blocked by or comes after another task, and only its content, to 62%; while HQ isn't in front nothing fades and the selection is gray.
- A block's header lines up with its sibling cards, and every chevron and description button sits in one column down the list.
- The fold control is a chevron in its three forms. Keys share one width, so titles line up. "N ready" is gone from the progress line. A Blocked task with no reason says "Blocked"; a Blocked block shows its red edge.
- A Blocked task holds its subtasks: they count as blocked, not ready.
- Moving several tasks at once no longer crashes: the cause is fixed (selecting several comes back in v14).
- The outline holds its height: no more rows cut off after a search clears, at any size.

**A task's window**
- Its status glyph at the title's left (a click moves it on, held for the list), its project and tags on one line, Blocked only when it is: the description and the subtasks are on the first screen.
- Then Description, Subtasks, Related tasks, Files and links, each one's action at the end of its label: Edit, Block… · Blocked By… · After…, Link….
- A subtask's window links to its parent.

**Sessions**
- A session that asks you something stays orange when one of its subagents finishes a tool.
- After `/clear` a session keeps its face, its name and its tasks.
- Close Session never types into a question or a permission prompt: it brings the session forward. A card whose Claude never started can be closed.
- Ghostty is asked off HQ's main thread, one call at a time, with a 3 s limit: a stuck Ghostty never freezes HQ.

**Reminders and GitHub**
- `hq remind --at "tomorrow at 15:00"` (or "friday at 3pm", "1h30") is that time; words it doesn't read are refused, and the reply says when.
- GitHub isn't asked at every click into HQ; it follows its back-off and rate limit. Linked PRs past the 60th are read too.
- A review asked again without a new commit waits for you again.
- A diagram that fails or hangs no longer blocks the next ones.

**Sessions' `hq`** (plugin 0.10.0)
- Two skills instead of three, each rule said once. `hq task tick`, `task edit --section` and `--replace` change one part of a description; `task show --deep` reads a story in one call; a description changed since the session read it isn't written over.
- `hq ls sessions --here`, cut lists that say so, a subtask takes its parent's project, `task add --link`, reminders in `task show`, `--name=value`, the JSON shape in `hq help`, which HQ build runs.

**For sessions working on HQ**
- `tools/check.sh` runs everything in about 90 s (13 min before): test copies side by side, waits on what shows instead of fixed sleeps, `--fast` while working. `./build.sh` installs only a tree the release gate passed.
- The gate tells the truth: test copies have their own preferences, snapshots reseed per page, a missing click target or a vanished check shows, a hung test copy is stopped with its stack, a crash's stack is in the summary.

## v13 · 2026-11-10

The task list, redrawn as cards: where a story stands, and what holds it, at a glance.

**Tasks**
- Each task is a card. A top-level task is a story: a big card with its title and its progress ("1 of 17 done", how many are doing, blocked and ready), its subtasks under it in a tray. A task with subtasks is a block, its subtasks indented.
- **Blocked**, **blocked by** and **after**. B blocks a task, with a reason or not: its card takes a red edge and the reason. ⇧B picks the task it waits on: a red chip on its card, a click shows that task. A picks the task it comes after. Selecting a task lights what's related to it and fades the rest; Escape unselects.
- A card's chevron shows all its subtasks, only the ones blocking another or doing, or none. ← and → do the same, ⌥← and ⌥→ for every task under it.
- Every card starts with its session's face, or a plain avatar when no session works on it (a click offers Start Session…). The key always shows. Links sit at the end of the line, one family of icons, a PR with its status (Draft, Approved, Merged).
- A button in a card's corner shows its description in the card. Space opens the task.
- The whole card drags. Between cards it moves, a line showing where. Onto a card, a menu asks: as a subtask, above, below, or a link (blocked by, after). No grip and no buttons under the pointer: the card's menu has everything.
- Under each list, a new task's card: click it, or ↓ on the last task, type, Return.
- One task is selected at a time; several come back in a later version.

**A task's window**
- What it's blocked by, comes after, blocks and is linked to, with Blocked By… and After…. Then its subtasks as the list shows them, the same cards and keys, and a New Subtask card.

**Pull Requests**
- A PR shows only on the task it's linked to, not on every task its session is on. Sessions link it where it belongs.
- HQ asks GitHub every 2 minutes, and the poll no longer times out with many linked items (PR #1).

**Sessions** (plugin 0.9.0)
- `hq task block` and `unblock`, `hq task link --blocked-by` and `--after`. `hq task show` shows a story's progress and what's ready. The skills tell sessions to block a task they can't go on with, and to link a PR to the task it's for.

**Fixes**
- A new task never takes the id of a deleted one. Before, it could inherit that task's files, artifacts and links, and become the task another one was blocked by.
- Tooltips show after 100 ms.

## v12.1 · 2026-11-10

A fix for the markdown editor.

**Fixes**
- Editing a description or a note no longer moves its text. Each line keeps its place and height; only what the marks add moves anything (`##`, `**`, a list's `- [ ]`, a code block's fences, a line they make wrap).
- In a task's window only the description's text turns into the editor: the card stays, outlined while you edit, and Done takes Edit's place. A note keeps its byline, labels and title while you edit it.

## v12 · 2026-11-09

**Tasks**
- A task row moves only by its **grip** (⠿, at its left under the pointer). The open hand shows over the grip, and the closed one while you press it. Dragged from anywhere else, its title included, a task is carried as a PR or a file row is. Dropped on another task, it links the two and neither moves. Dropped on a session card, it links to that session. Dropped in Ghostty, it types the task's line.
- Dropping a task on another shows it under that one only, and unlinking it there leaves the other task alone. Before, both showed each other and Unlink removed both.
- A little less space between top-level tasks (12 pt, was 16).
- **Remind Me…**: the alarm among a task row's actions under the pointer, and in its menu and its window, opens New Reminder about the task. The task is linked, and its title is the reminder's words until you type your own. PRs, files and artifacts have it too, in their menus and windows, and File › Remind Me… works on whichever is open or selected.

**Copy**
- **Copy**, in every item's menu and as the first button in its window, copies one line per item: its kind, key and title, ready to paste for a session. "Task T-12: Retry budget", "PR acme/registry#418: Retry budget", "Session <id>: its name", `File "<name>"`, "Artifact <address>: its title". ⌘C copies the selected rows or card, and a click on a task's key copies its line. Copy Key and Title is gone: Copy does it.
- Anything dragged out of HQ gives that same line, a session card included: dropped in Ghostty, it types the session's line. Before, a card dropped outside HQ was refused and slid back.

**Descriptions and notes**
- The editor looks like the text it edits: the same font and sizes, headings large, the marks dimmed, only code in mono. Switching between reading and editing moves nothing, and the box grows with its text.
- A double-click on a description (in the outline or the task's window) or on a note edits it with the caret where you clicked.
- Return continues a list (`-`, `1.`, `- [ ]`, `>`) and ends it on an empty item; Tab and ⇧Tab nest a list item and take it back out.
- ⌘B, ⌘I and ⌘K mark the selection bold, italic or as a link (to the address you copied); an address pasted over words links them. ⌘I no longer opens the task while you edit its description.
- A click on a checkbox in the editor ticks it. In the rendered text, done items step back.

**Notifications**
- A notification about a PR or an issue shows its title after "registry #418", quieter, cut with an ellipsis when the row is short. Review requests show it the same way.
- A row you read, complete, put Later or edit moves to its section at once. The selection goes to the next row, so E, E, E works down the list, and ⌘Z brings a row back.

**Pull Requests**
- Reviews keep up: HQ asks GitHub every minute while its window is on screen, also beside Ghostty. Before, that was every 5 minutes unless HQ was in front. It also asks a few seconds after you leave a PR's page or submit a review in it.

**Sessions** (plugin 0.8.1)
- Tasks have no type any more, in `hq` and its skills too: sessions no longer spend a command setting one. `#bug` in a title is a tag. `--type` is gone: a session still passing it gets an unknown-option error. Older notes keep their `type:` as written.

## v11.1 · 2026-11-09

A stability release.

**Fixes**
- Dragging a task out of the outline and dropping it elsewhere in the window no longer crashes HQ. The rows now hold still until the drag has really ended.
- Nothing moves on its own: a done task stays where it is until you move it, or a session does through `hq`. Before, done tasks left Tasks for the Backlog the next morning, and a done task you brought back to Tasks went straight back.
- A task's row shows the face of its own session, open or folded. Before, a folded task showed its subtasks' sessions too, so opening it changed its face.
- Closed Sessions no longer fills with empty "hq" sessions. The claude daemon behind background sessions starts spare Claudes and kills them seconds later; a session that ends with no prompt, name or link now leaves no record, and the ones already there are gone.
- A title you edit takes the row's width at once, also when you go straight from another title or a new task.
- The disclosure triangle shows the pointing hand, and so does a row's description toggle when it shows at rest; a check now sweeps every row control for it.
- A session started in the background (`claude --bg`): a click on its face brings forward the Ghostty tab that shows it, else its window says it runs in the background. **Close Session** stops it (`claude stop`); its conversation stays, to resume. Before, the click opened its window and Close Session did nothing.
- Close Session on a session HQ can't reach opens its window, which says so, instead of doing nothing.

**Sessions**
- **Fork Session**, in every session menu: a new session with this one's conversation so far, in a new Ghostty tab, as an ordinary session HQ focuses and closes like the others.

## v11 · 2026-11-09

**Slack**
- A Slack message, thread or channel links to a task or a reminder as a pull request does: paste it in **Link…**. Under a task it's a chip with the channel at rest ("#registry"), and "Noor in #registry: its first line" under the pointer. A double-click opens it as a click on a Slack link does: in the Slack app, at the message, the thread or the channel.
- **Settings › Slack**: paste a user token, kept in the Keychain. HQ reads a linked message once to name it. It never writes to Slack and follows no conversation.
- Copy a message's link in Slack, then **New Task…** or **New Reminder…**: it comes with the link, named after the message. That copy comes to each new one until you remove it with ×.

**Tasks**
- **New Task…** (⌘N, ⌥⌘N for the Backlog, +, the menu bar and the Dock) opens a small sheet: title, description, Tasks or Backlog, project, links. The task goes at the end of Tasks or the top of the Backlog, and its row is selected.
- The New Task line under each list still adds in place; a Slack link pasted there becomes the task's link.
- **Link…** lists matches as you type: ↑ ↓ or the pointer move, Return links one.

**Notifications**
- **New Reminder…** has Links too: anything Link… finds, or the Slack link you copied.

**Sessions**
- Faces come in nine skin tones, three light, three medium and three deep; before, most read brown or darker.
- A new session's face takes a skin tone no open session wears, in the group the grid shows least, so the grid mixes light, medium and deep. Existing faces change their skin once; the rest of each face stays.
- **Randomize Face** in a session's menu (a card's, a face's, Session in the menu bar) draws another face for it. Undo gives the old one back.

**HQ**
- **Restart HQ**, right above Quit HQ in the HQ menu and the menu bar icon's menu: HQ quits and opens again.

**The hq command, and hq plugin 0.7.4**
- `hq task link` and `hq remind --link` take a Slack message's link, and `hq task show` lists it as one. The skills say so.

**Fixes**
- The pointing hand shows over the links under a task every time, not only now and then.
- Scrolling no longer catches on its first step: the cards behind Tasks and the Backlog are drawn by the GPU now.

**For contributors**
- The flaky 500-task scroll check passes run after run; a stall report says which step was the worst.

## v10 · 2026-11-07

**Notifications**
- Pull requests waiting for your review stand in **Needs You** until you review them. Review opens one; Later puts it away until a time, as on any notification. They count in the bell, the menu bar and the Dock.
- **New Reminder…** (+, ⌃⌘R, the menu bar or the Dock) opens a small sheet of its own: what, when, important, the keyboard in the text. The center no longer has Remind Me….
- A review's or a comment's notification opens its pull request at that review or comment.
- GitHub notifications show when it happened, not when HQ heard of it.
- Earlier is folded by default; a click on its title shows it, as a page section.
- No more Mark All Read: each notification is read, done or put Later on its own.
- No unread dot on rows: faces and tiles line up on the left, as in the other lists; a bold name still says unread.
- A reminder's menu says **Remind Me** ▸ In 1 Hour, This Evening, Tomorrow, Next Week, Pick a Time….
- A reminder that links a task, a pull request, a file or an artifact shows on its row: a small alarm before the title, orange once it's due and important. A click opens it in the center.
- GitHub's catch-up goes as far back as its lookback says (Settings › GitHub, 10 days), from before v9 too.

**Menu bar**
- HQ's own mark, its ring and dot, instead of a bell: orange with the count while something needs you, blinking until you open the center.
- A click opens its menu: Open HQ, Notifications, New Task, New Reminder…, **Focus** ▸ a running session with its face (those waiting on you first), Quit HQ.
- Open HQ, and the Dock menu's items, bring HQ's window to the front from any app, also after ⌘W hid it.

**Toolbar**
- One row: the bell and + on the left, the section bar in the middle, the search on the right. On a window under 960 pt wide the section bar steps aside.

**Tasks**
- The links under a task are short until you point at it or select it (T-34, #418, a file's first letters), and closer to its title.
- A task's progress ring shows once something under it has started; all still to do, there's none.
- **Link…** in a task's menu and in Task › Link…: one search for tasks (by key or words), files, artifacts and pull requests, or paste any link.
- Any web page can be linked to a task: it shows under the task with a link icon and opens in the browser.

**The hq command, and hq plugin 0.7.3**
- `hq task move T-12 doing` lists the subtasks still todo, to move each as it starts.
- `task link`, `task unlink`, `link` and `task add --parent` refuse a task the session isn't on, unless `--not-mine`, as `edit`, `move` and `delete` do.
- `hq task link` takes any web address. A title can start with `--`, after a bare `--`.

**For contributors**
- What v1–v9 taught is now in the docs:
  - CLAUDE.md is rewritten;
  - ITERATION.md says how an iteration runs, from start to release to close;
  - DESIGN.md has §18 (every gesture on every element) and §19 (what was removed, and why);
  - PLAN.md has §12 (AppKit in SwiftUI, Swift 6 recipes).
- `tools/check.sh` runs every check in one go, and `build.sh --dev` waits while it runs.
- `tools/docs-lint.sh` holds the docs and skills to `hq help`.
- The UI test checks that every clickable on screen sits inside its containers.
- The self-test holds the menus and Settings › Keys together.
- Fixed: `build.sh` failed with "binary is older than…" after a checkout.
- Fixed: Settings › Keys missed Copy Link (⇧⌘C).

## v9.1 · 2026-11-07

**The hq command, and hq plugin 0.7.2**
- `hq task add` puts a task at the end of Tasks; `--backlog` puts it in the Backlog, which sessions do only when you say so.
- The skills have sessions read their task again between pieces of work and before finishing: you may edit it or add subtasks meanwhile.

## v9 · 2026-11-07

**Notifications**
- One bell replaces "need you", "new", Review Next and Mark All Seen.
  - Nothing waiting: a plain bell.
  - Only updates: their count as a badge.
  - Something needs you: a filled orange bell with that count, breathing until you open it.
- ⌘J or the bell opens the **notification center**, a sheet like a file's. It has four sections:
  - **Needs You**: sessions that wait on you, each with Focus; pings; important reminders that are due.
  - **Updates**: what sessions tell you; reviews, comments and failed checks on your PRs; review requests; replies and mentions.
  - **Later**.
  - **Earlier**: what you read or did in the last day.
- **A row** reads like a macOS notification:
  - who and when, then two lines of text (all of it once you select the row), then its links;
  - unread rows are bold with a dot, and nothing is dimmed;
  - a link opens over the center, and Back returns to it.
- **Acting on rows:**
  - Later, Read (Done for a reminder) and More show on hover.
  - Keys: ↑ ↓, Return opens, E reads, L puts it Later, ⌫ deletes, ⌘C copies its text.
  - Mark All Read (⇧⌘J) is in the header.
- One row per session and per PR: a new event updates its row. Bots and your own actions never notify.
- **Reminders**: New Reminder… (⌃⌘R, in the + menu) or Remind Me… in the center, with any text, a time, and Important or not.
  - A reminder is a to-do: it stays until you mark it Done (E). Opening what it links doesn't complete it.
  - Edit one in place with Return, Edit or a double-click.
- **One When picker** for Later, a reminder's time and its edits:
  - type "tomorrow 9am", "in 2h", "fri" or "next friday at 3pm";
  - or pick In 1 Hour, This Evening, Tomorrow, Next Week, or a date and a time.
- A macOS banner, the Dock badge, and a new bell in the menu bar with its count show what needs you, from any app.
- **HQ catches up after being off**:
  - reminders that came due;
  - what happened on GitHub in the last 10 days (Settings › GitHub › Notifications, 3 to 30 days);
  - what sessions did meanwhile: `hq hook` keeps their events while HQ is closed, and HQ replays them at launch, so a session that started waiting on you shows in Needs You, with a banner.
- Gone: the blue dots on rows, chips and the section bar, the blue glow and the blue sky. A session that ends its turn shows Done on its card, lightly, with no glow and no blink.
- Turn off Claude Code's own notifications in Ghostty: HQ's banners replace them. Set `"preferredNotifChannel": "notifications_disabled"` in `~/.claude/settings.json`.

**Tasks**
- No more Review status: Todo, Doing, Done. A task in Review becomes Doing, and its reason becomes a notification.

**Toolbar**
- The + menu sits beside the bell, with New Reminder….
- Fixed: the pointing hand over the bell and + showed late, and stayed after the pointer left.

**App**
- HQ opens at login. Settings › General turns that off.
- Settings › Keys lists the notification center's keys.

**The hq command, and hq plugin 0.7.1**
- `hq notify "…"` tells you something is ready; `--important` pings you. To a session, "ping me" means that.
- `hq remind "…" --at "tomorrow 9:00"` sets a reminder.
- `hq ls notifications` lists them.
- `hq notification done|delete <id>` lets a session clear a ping or reminder of its own that no longer holds.
- The skills have sessions keep finished work in Doing and notify you what to check; you move it to Done. They move a task to Done themselves only when it needs no look from you.
- `hq task move … review` is refused, pointing to `hq notify`.
- `--link` takes a file name with a comma in it.

**For contributors**
- Fixed: UI checks that failed now and then:
  - a click on a task's key;
  - the outline checks after it;
  - a chip in the center.

## v8 · 2026-11-06

**Pull requests**
- Each row says when: in Reviews when your review was asked ("asked 2h ago"), in Yours when the PR last changed ("updated 5m ago").
- A click on a row's face shows its session's menu under the face, as on a task, with Start Another Session on the PR. Ended sessions too.
- Refresh, and Reload in a PR's or an artifact's window, turn while they load.
- Fixed: Copy Link in a PR's or an artifact's window changed size once clicked.

**Sessions**
- No more Hide: every open session stays on the grid. The eye button is now **Closed Sessions** (a clock and its count): the sessions closed in the last 14 days, to resume one.
- Fixed: on a wide window, a row's 4th card sat past the page's edge, and a click on its face did nothing.

**Tasks**
- A click on a task's key, at the right of its row, copies its key and title.
- Fixed: a double-click on a title edited it but unselected its row; so did a click on a selected row's status.

**The hq command, and hq plugin 0.6.11**
- `hq task delete` and `hq file delete`: their notes go to the Trash. Without `--yes` they only say what they would delete.
- A session can't change a task it isn't on by mistake: `hq task edit`, `move` and `delete` refuse, naming the task, unless `--not-mine`.
- `hq task history T-12` shows what sessions changed in a task through `hq`; `hq task undo T-12` puts back the latest change.

## v7.1 · 2026-11-06

**Performance**: at rest HQ went from about 40% CPU and 430 MB to under 1% and about 80 MB, with nothing changed on screen.
- Working faces sway and cards breathe on the system's animation server: HQ no longer redraws them dozens of times a second.
- The sky is drawn once per mood: no more memory spike of about 250 MB at launch and at each mood change.
- A session's tool calls no longer redraw the page, nor does a GitHub poll that changed nothing.
- With two working sessions on one task, its row's face changes at the next redraw (within 30 s), not at each tool call.

**For contributors**
- `tools/perf.sh --check` holds HQ to CPU and memory budgets; `tools/perf-lint.sh` flags per-frame redraws and drawing through SwiftUI's GPU renderer.

## v7 · 2026-11-06

**Pull requests**
- **Reviews** (was *Waiting for your review*) lists every open PR you review that nobody approved yet, the ones you already reviewed included.
- A filter on the card replaces *Show Reviewed*: Not Approved (the default), Waiting for You, All.
- Reviews sort by when your review was asked, Yours by last update: the newest on top.
- **Copy Link** in a PR's and an artifact's window (⇧⌘C).
- A click on a new (blue) PR, file or artifact marks it seen, as it does for a task.

**Sessions**
- Cards are one row, a third shorter: the state and the time sit on the right. Four in a row when the page is wide enough.
- A click on the face of a session HQ can't bring forward opens its window, which says why, instead of doing nothing.

**Tasks**
- A task's description toggle sits right after its title: there when it has one, accent while it shows, under the pointer to write one.
- The progress ring shows a task's subtasks by status: done in green, review in orange, doing in yellow.
- The links under a task act like everything else: a click selects, a double-click opens, a right-click shows the menu.
- Fixed: a task could show none of its subtasks until a restart, when one of their notes was read while iCloud was still writing it.
- Fixed: a held ⇧-arrow could carry a task out of its parent. It now stops at the edge; a single press works as before.
- Fixed: a task's disclosure could sit off its line after an indent, an outdent or a move between lists.
- Fixed: the attention dot touched the drag grip.

**hq plugin 0.6.10**
- `hq ls prs` follows the page: Reviews, then Yours, each with its status.
- `hq-tasks`: a subtask moves to Doing before Claude touches it, not only its parent.

## v6 · 2026-11-06

First public release: the cockpit (sessions with their faces, pull requests, files and artifacts, Tasks and the Backlog as one outline), the `hq` command and the Claude Code plugin.
