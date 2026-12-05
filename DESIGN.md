# hq — design

How HQ looks, moves and speaks. HQ is open all day on the right half of the screen, next to Ghostty, so every choice here is judged by one question: does it stay pleasant at hour eight? The general rules come from bama's `mac-design`, `design-system`, `layout-grid` and `ux-design` skills. This page holds only what's specific to HQ, and wins where they differ.

HQ is a **cockpit** (2026-11-04): one page the user lives on, everything else in a sheet over it. Sessions with faces, pull requests, and tasks as one outline, their backlog in it (one list since 2026-11-16, T-471). No folders, no sidebar, no views, no comments.

## 1. Feeling and principles

**Feeling: calm, instant, sure, and a pleasure to look at.** HQ is quiet until something needs the user. Then it's obvious what, and one key away. (Look reworked 2026-11-05, T-218: the HQ file "HQ UI rework plan" says why.)

1. **Attention is earned.** Only what needs the user is orange (a session that waits on them, a ping, a due reminder, a PR waiting for their review). The page shows state, so nothing on it is "new" but what people wrote on a PR, counted on its row until the user reads it (§6, 2026-12-01, T-893: HQ keeps no list of events to read once any more; §11). A working session's face moves (§10), and a card that needs the user and the toolbar's who waits glow and breathe until he looks (§11); nothing else loops, pulses or spins.
2. **Native structure, tailored detail.** Apple's toolbar, sheets, menus and Settings. Custom parts only where content needs them: faces, status glyphs, session cards, outline rows, chips.
3. **Depth says what's an object.** Content sits on raised cards over a calm canvas; the page's top carries a soft sky that follows the day (§12). Liquid Glass is the layer that floats over it all: the toolbar, the section bar, each section's controls, hover controls, the modal's header.
4. **One glance, little scrolling.** The page answers, top to bottom: what waits on GitHub, what my sessions do, what they wrote, what I'm working on, what's next. Tight, macOS text sizes; cards fit their rows, nothing reserves empty space. The only ornament is the sky, and it carries the day's state.
5. **Stable.** The user orders sessions and tasks themselves; nothing reorders on its own except an ended session leaving the grid (§5). A task moves only when the user, or a session through `hq`, moves it (2026-11-09, T-345).
6. **Instant.** Every key and click shows its result in the same frame. Local data never shows a spinner. Undo instead of confirmation dialogs.
7. **Keyboard first, drag friendly.** The outline is edited like a markdown todo file; drag and drop is buttery smooth and always shows where the item lands.
8. **A click selects, a double-click opens.** Everywhere: session cards, task rows, PR rows, chips, the modal's rows. Text is the exception: a double-click on a title or a description edits it. So are the links in a session's ping box: a click opens them (§5). Every gesture on every element: §18.
9. **Siblings match** (2026-11-07). Parts that do the same job are one DesignKit part and act the same: task, PR, file, artifact and notification rows share their left side, their selection (`RowHighlight`) and their gestures; link chips, faces, header controls, pickers (`WhenPicker`) and an empty section's line on its header (`SectionNote`, §4) are each one part, and so are a window's big search field (`ModalSearchField`: what it searches or "2 of 8" at its end, Escape clears then closes; the Archive, Closed Sessions) and what a search shows when nothing matches (`SearchEmpty`, the search icon over "No closed session has “x”"; the Archive, Closed Sessions and Quick Open; 2026-12-04, T-1148). A change to one kind is made to all of them, or it waits.
10. **One mark per meaning** (2026-11-07). No dot, badge or tint repeats what a tile, a bold title or a section already says; every count's tooltip says what it counts. What was removed and why: §19.

## 2. References

| App | Take |
|---|---|
| Bike, Workflowy, Things | An outline edited as text: Return adds, Tab nests, the row is the field. Quick entry that stays open for the next item |
| Linear | Status glyphs as one drawn family (14 pt, 1.5 pt stroke). Type icons with a tint as a label. "Structure should be felt, not seen" |
| GitHub | Pull request states (their colors until T-1005: HQ keeps merged's violet alone); review and checks as words |
| Mail | An unread dot that goes once read; Remind Me puts a message away until a time, then brings it back |
| Raycast | Quick Open: a big field, scannable rows, each action's shortcut shown next to it |
| Ghostty | Native first ("behave like you expect an application to behave") |
| Things 3 | A big bold title, each list's symbol on its own color, whitespace, a status change you feel (the pop) |
| Linear (March 2026 refresh) | "Don't compete for attention you haven't earned": labels as neutral capsules with a color dot, quiet icons, controls that recede |
| Reminders, Settings | White grouped cards on a gray window, generous corners |
| Photos (macOS 26) | A floating glass control over scrolling content: the section bar |

## Areas

Each area has its own file, its § number kept. A view's change reads this page, its area and §18's rows for the elements it touches.

| § | Area |
|---|---|
| 3 | [Window and toolbar](docs/design/03-window.md) |
| 4 | [The page](docs/design/04-page.md) |
| 5 | [Session cards](docs/design/05-session-cards.md) |
| 6 | [Pull requests](docs/design/06-pull-requests.md) |
| 7 | [The outline: Tasks and Backlog](docs/design/07-outline.md) |
| 8 | [The modal](docs/design/08-modal.md) |
| 9 | [Markdown and Mermaid](docs/design/09-markdown.md) |
| 10 | [Faces](docs/design/10-faces.md) |
| 11 | [Waits, pings and reminders](docs/design/11-waits.md) |
| 12 | [Look](docs/design/12-look.md) |
| 13 | [Commands and keys](docs/design/13-commands.md) |
| 15 | [Setup, health, Settings](docs/design/15-settings.md) |
| 16 | [Parts, gallery, sample data](docs/design/16-parts.md) |
| 17 | [Review](docs/design/17-review.md) |
| 18 | [Interactions](docs/design/18-interactions.md) |
| 19 | [Gone](docs/DESIGN-HISTORY.md): what was removed and why, and the Retired names |

## 14. Words

| Term | Means | Not |
|---|---|---|
| Session | one Claude Code conversation | chat, agent, run |
| Needs you | waiting on the user: a session that asks, wants a permission, has a plan or failed; a ping; a due reminder; a PR waiting for their review | blocked, pending |
| Ping | a session's word that it waits on the user: on its card and its face until they look (T-893) | notification, alert |
| Update | a notification that doesn't need the user: what a session tells them, a review or comment on their PR | news, new |
| Read | a notification the user is done with (Read, E) | seen, dismissed |
| Later | a notification put away until a time; it comes back at its level | snooze |
| Reminder | a notification set for a time, by the user or a session | alarm, todo |
| Working, Idle, Done, Ended | the other session states | busy, finished |
| Asks, Permission, Plan ready | a state capsule's short words for a question, a permission and a plan; the sentence ("Asks a question", "Wants to run Bash") is in its tooltip, its window and its terminal (T-964) | Question, Needs permission |
| Team | a session and the sessions it started, by `hq` or from the page, in its card | group, tree, children |
| Role | what a session starts as: a note in `hq/roles/`, its text sent at start, resume and compact | persona, agent type, profile |
| Leader | the role that follows a story and keeps it moving, never writing the code | manager, boss, orchestrator |
| Worker | the role that works on one task and reports to its leader | subagent, helper |
| Move Under, Make Root | put a session in another's team; make it top-level again | reparent, detach |
| Focus | bring a session's terminal forward in Ghostty | open in Ghostty |
| Start | a new session in a new Ghostty tab | start in Ghostty |
| Open | a note in Obsidian; a page in the browser; an item in the modal | jump to |
| Resume | start an ended session again in a new Ghostty tab | restart |
| Start Again | start a session that didn't start once more, as it was asked for | retry, relaunch |
| Restart Session | quit a running session's Claude and resume it in the same tab, to pick up a newer Claude Code | reload, relaunch, update |
| Clear Conversation | /clear in a running session: it starts afresh on its card; Closed Sessions' search finds the conversation before | reset, new chat, wipe |
| Task · Todo, Doing, Done | a piece of work and its statuses | issue, ticket, card |
| Tasks | the list: todo and doing at rest, the backlog and done behind its toggles | board, inbox |
| Backlog | a status: later, hidden until the Backlog toggle shows it (2026-11-16) | someday, icebox |
| Project | a larger effort a task belongs to | folder |
| Tag | a `#word` on a task | label |
| File | a note in HQ's Obsidian folder | doc |
| Artifact | a page Claude published on claude.ai | link |

Reasons read as sentences without a subject: "Wants to run Bash", "Asks: …", "Plan ready for review", "Failed: …".
