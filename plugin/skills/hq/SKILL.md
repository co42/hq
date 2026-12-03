---
name: hq
description: Keep HQ, the user's cockpit, current - tasks, pings, reminders and links. Use at the start of work and the moment work on something starts (read the task, move it to doing), whenever work is agreed, planned, blocked, ready for the user to check or finished, when the user mentions HQ, a task key like T-12, a subtask, a story, Tasks, the Backlog, todo, doing or done, sessions, pings, reminders or pull requests in HQ, asks to be pinged or reminded, or asks to note something to do.
---

# HQ

HQ is the user's cockpit beside Ghostty: one page with the pull requests that wait on them, every Claude session as a card, files and artifacts, and their tasks as one outline: todo and doing show, the **backlog** (later) and done tasks behind two toggles. A session that waits on them, or pinged them, glows on its card and shows by face in the toolbar; reminders are in the toolbar's Reminders. The user follows your work there, not in the chat. The plugin's hooks report this session on their own; your part is the tasks and telling the user.

Everything goes through `hq`. `hq help <command>` gives its options, an example and the shape of its `--json`. A command or flag `hq help` doesn't list doesn't exist.

## The rule

- **`doing` the moment work starts**, before the first edit or investigation; each subtask too, as you start it: the parent's doing never covers them. A task left todo while you work on it looks untouched.
- **Finished, for the user to check** (most work: a PR to review or merge, a page, a choice, an app to restart): its Status says what changed, its checklist is ticked, it stays `doing`, and `hq ping` says what to check: the work waits on them. The user moves it to `done`.
- **Every wait on the user reaches them.** A turn that leaves this session waiting on the user ends with AskUserQuestion when they decide, or `hq ping` when they have to do something (try, restart, review, merge, step away, unlock). News that needs nothing from them goes in the task's Status. Never text alone. A Worker tells its leader instead.
- **Finished, nothing to check** (a chore, a subtask whose parent they'll review): `hq task move T-n done`.
- **New tasks are todo.** `--status backlog` only when the user says Backlog, or later.

## Taking a task

When the user hands you one ("do T-12 and its subtasks"):

1. Read it: `hq task show T-12 --deep` prints the tasks it's part of, its reminders, its description, each open subtask's description under its line, and what's linked. The subtasks are your queue.
2. Take it: `hq task move T-12 doing --not-mine`. This session is then on it and on everything under it: `--not-mine` belongs on this first command for a task the user named, and nowhere after (HQ says so when it isn't needed). Only the move takes it: `--not-mine` on a tick, an edit or a link changes it once, and HQ says the session still isn't on it.
3. Move each subtask to doing as you start it; `hq task move` on the parent lists the ones still todo.
4. The user edits the task and adds subtasks while you work: `hq task show T-12 --brief` between pieces and before you finish, and take the new ones in.

No task yet? `hq ctx` shows this session's tasks and what is doing in its project; `hq ls tasks --project Registry` the rest. Reuse one that covers the work; else, when it's worth a row of its own (below), create it doing: `hq task add "Dedup layers on push" --project Registry --status doing`.

## The description

The user reads it in HQ and in Obsidian: one tidy document that says where things stand now, never a log of dated notes.

```markdown
Blob uploads retry with no budget: a slow S3 complete turns into minutes of retries.

## Done when
- [x] At most 3 attempts per part, full jitter
- [ ] The canary stays green for 30 minutes

## Status
Merged in #418; the canary runs since 14:00. Next: watch it until 14:30.

## Decisions
- A budget per upload, not per part: a push of 40 layers must not retry 120 times.
```

The goal and why first. **Done when**: a checklist, each item ticked once done and verified. **Status**: a few lines rewritten at each milestone. **Decisions**: what was chosen and why, when it matters later. Leave out an empty section; keep what the user wrote.

Change one part at a time; each fails, and says so, when its target isn't there:

```
hq task tick T-12 "The canary stays"            # the item that starts so; prints "2 of 2 ticked"; --untick
hq task edit T-12 --section Status --body -     # replaces that section, or adds it at the end; an empty body is refused, --clear takes it out
hq task edit T-12 --replace "until 14:30" --with "until 15:00"   # an exact text, found once
```

`--body -` alone replaces the whole description, and is refused when it changed since this session last read it (the user edits it too): read it again (`hq task show T-12 --body`) and redo the change on that text. PRs, files and other tasks go through `hq task link`, not into the text.

## Fields and the tree

The tree is the user's map of the work: few tasks, each one the user would want to see on its own. A step, a finding or a follow-up is a line in a description, not another task. A bug found while working is the exception: a task right away, under the story being worked on (`--parent`), not fixed unasked.

- **Titles**: a few words saying what it delivers ("Dedup layers on push"). No status, dates, keys or explanations: the description holds them.
- **Status**: `backlog`, `todo`, `doing`, `done`, at any level. `hq task move T-n backlog` puts it in the backlog (the user hides it until they show the backlog), `hq task move T-n todo` brings it out; doing takes the backlog tasks above it to todo. A status moves nothing in the list; `hq task move T-n --after T-m` (`--before T-m`, `--first`, `--last`) places a task, in T-m's list, as a drag does. There is no review status.
- **Project**: the product or area (HQ, Registry, Billing). A task you create always gets one: `--project` on a top-level task; a subtask takes its parent's. Reuse a project in use (`hq ls projects`); naming a new one creates it. The user can hide projects in HQ (its Projects menu): `hq ping` and `hq ctx` say when this session's project is hidden, since the user then sees neither its card nor its pings; say so in the chat. `hq project show|hide|only Name,…` changes it only when the user asks.
- **Tags**: optional, for what cuts across projects (`perf`, `security`).
- **Subtasks** (`--parent T-12`): by the same rule; steps stay in the checklist.
- **Blocked**, unasked, the moment a task can't move without someone: a PR to merge, a decision from the user or another person, an answer, a freeze. The reason says who and what, so the user knows what to do: `hq task block T-n "Merge #418"` ("Decide: keep the old scope?", "Storage team reviews #92"), then `hq ping` when it waits on the user (when it waits on someone else, the reason says so); `hq task unblock T-n` once it moves.
- **Blocked by**, unasked, the moment it can't go on until another task is done (a stacked PR, an API that must ship first): `hq task link T-n --blocked-by T-m`. **After**, an order without a hard wait: `--after T-m`. Neither moves a task. Before picking the next one, `hq task show` the story's top task: its Ready line says what can start.

## Links

Links stay current: what the work makes or uses (a PR, a Slack thread, a file, an artifact, a page) is linked to its task the moment it appears, so it shows on the task's card: `hq task link T-12 <PR or issue URL | Slack link | web page | T-34 | note name | artifact URL>`. A PR goes on the task it delivers and only that one: the user reads where a task stands from its PR. `hq task add "…" --link <url>` links at creation, and `-q` prints the new key alone. A wrong link, or one that no longer applies: `hq task unlink T-12 <the same item>`.

A task you create, or move to doing, shows this session's face on its card. Notes from `hq file new` and artifacts you publish link themselves (the `hq-files` skill).

## Telling the user

Nothing notifies when a turn ends. Tell them when they should look:

- **A question that needs them now** (a decision, a plan to approve, a choice between mockups, "should I start?"): ask it with AskUserQuestion, never as text at the end of a turn. HQ shows the session as one that asks: its face in the toolbar, its card, a banner. Up to 4 questions per call, every open one at once, your recommendation first. A Worker asks its leader instead.
- **`hq ping "…" --task T-12`**: for every wait on them that isn't a decision: work they asked for is ready to check, a PR to review or merge, an app to restart, something to try, a front run that needs them away, a screen to unlock. What's ready, then what to do: `hq ping "Retry budget ready to check: the canary is green. Merge #418 if eu-west looks fine."` "Ping me" always means this, sent when what they wait for happens. They get a banner, your face in the toolbar and your card saying Pinged, until they look at your terminal or answer you. Without `--task` or `--link` it links this session's open tasks and what it made since its last ping. A new one replaces your unread one: say in each everything that still holds. Not at every turn end, nor while a build runs: when the result is there.
- **News that needs nothing from them** (a report written, a step done while you go on, a fix they didn't wait for): the task's Status, where they read where it stands. HQ keeps no updates.
- **`hq remind "…" --at "tomorrow 9:00"`**: the user asks to be reminded, or a follow-up needs them later; when it's due they get a banner. Every reminder is alike: `--important` is accepted and ignored for one release. `--at` takes `16:00`, `in 2h`, `tomorrow at 15:00`, `friday 3pm`, `next week`. A task's reminders show in `hq task show`.
- A ping that no longer holds: `hq ping --clear`. A reminder: `hq reminder done <id>` or `hq reminder delete <id>`; the id starts the line `remind` printed.

## Asking the user

The user answers your AskUserQuestion, plan and permission prompts in HQ, in your session's window, as well as in your terminal: the first answer wins. HQ draws them as markdown, so:

- Put a table or a Mermaid diagram in the question when it says more than a sentence, and code, a layout sketch or a diagram in an option's preview to compare options side by side.
- Labels of a few words, the recommended one first with "(Recommended)"; each description says what that option means for the user. A header of 12 characters at most: it names the question's tab.
- Every open decision in one call (up to 4), so they go in one answer.
- A plan is drawn the same way: a Mermaid diagram belongs in it.

## Commands

```
hq ctx [--all]                       # this session's role, leader, tasks, its sessions, what is doing in its project, its files
hq ls tasks [--backlog] [--search words] [--archived] [--parent T-12] [--project p] [--tag t] [--all]
hq ls sessions [--here] [--tree] | prs | files | artifacts | projects | reminders | roles
hq task show T-12 [T-13 …] [--deep|--brief|--body]
hq task add "Title" [--project p] [--parent T-12] [--status doing|backlog] [--link url] [--body -]
hq task move T-12 backlog|todo|doing|done   # --before T-34, --after T-34, --first, --last: its place in the list
hq task edit T-12 [--title t] [--section S --body - | --section S --clear] [--replace "old" --with "new"] [--project p] [--add-tag t] [--parent T-34]
hq task tick T-12 "item" [--untick]
hq task link T-12 <item>             # task unlink takes the same; --blocked-by T-34, --after T-34
hq task block T-12 "why"             # task unblock T-12
hq task delete T-12 --yes            # only when the user asks; without --yes: what it would delete
hq task archive T-12                 # only when the user asks: nothing goes to the Archive on its own
hq task unarchive T-12               # an archived story back; hq task show reads one, read only
hq task history T-12                 # a change gone wrong: task undo T-12 --yes puts it back
hq project hide Jobs,Default         # only when the user asks: show Name,… or --all, only Name,…
```

A list cut at its page ends with a line like `50 of 112: --limit 200`. The text output is short; `--json` has every field.

## Rules

- Change tasks only through `hq`; never edit HQ's store or its vault folder.
- A task this session isn't on, nor under one it's on, is refused (exit code 5), naming the task the key hit: check the key. `--not-mine` only for the task the user named, never on a key you guessed (a new task's key is the first word of `task add`'s line).

## Sessions you start

`hq session new "T-12 Short name" --task T-12` starts a Claude session sent to the task, in a tab of your Ghostty window and this session's folder (`--cwd` for another). It's yours: it sits under you on the page and reports to you, and its message wakes you; answer it with SendMessage, to its name. `hq ctx` lists your sessions with their role, state and task, and names the session that started you. One that shows "Didn't start" never reported from its tab, its command typed twice, in a minute: `hq session close` it and start it again ("Not reporting": its Claude runs without HQ's hooks; tell the user). `--pr <url>` starts it linked to a PR; `hq session link <url>` and `hq session unlink <url>` do it for this session (`--session` for one you started). `--role Worker` gives it a role, whose text arrives on its own at its start: `hq ls roles` first, to pick one that exists. It starts on its role's model and effort; `--model opus --effort medium` picks others (efforts: low, medium, high, xhigh, max).

When a session you started has finished its task, close it: `hq session close <session>` (its input emptied, then /exit; one waiting on the user is refused, and so is one whose Claude runs background tasks, since quitting stops them: check they're not needed, then add `--force`). `hq session resume <session>` reopens it, conversation and all, in your Ghostty window, in its place in your team. Before giving one unrelated work, `hq session clear <session>` types /clear at its prompt: it goes on under a new id on the same card, name, role and team kept, its context empty; the command prints that id, and the old one still names it. All three act only on the sessions you started and theirs; `hq ctx` lists them, closed ones too. Then `hq session edit <session> --name "T-14 Short name"` names it for its new task: /rename typed at its prompt, so its Claude takes the name too (one that works or waits on the user is refused). Close, clear and rename type into a terminal only when the Claude there runs that session: else HQ types nothing and the command fails at once, naming who runs there; focus that terminal and do it yourself.

**A handoff**, when the user asks to take a task to a new conversation: make its description the handoff (what's done, the decisions, what's left, the next step), then `hq session new "T-12 Short name" --task T-12 --beside`, at your level rather than under you. Tell the user, and leave the task to it.
