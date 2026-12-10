---
name: hq
description: Keep HQ, the user's cockpit, current - tasks, pings, reminders and links. Use at the start of work and the moment work on something starts (read the task, move it to doing), whenever work is agreed, planned, blocked, ready for the user to check or finished, when the user mentions HQ, a task key like T-12, a subtask, a story, Tasks, the Backlog, todo, doing or done, sessions, pings, reminders or pull requests in HQ, asks to be pinged or reminded, or asks to note something to do.
---

# HQ

HQ is the user's cockpit beside Ghostty: their pull requests, every Claude session as a card, files, artifacts, and their tasks as one outline (the **backlog**, later, and done tasks behind toggles). The user follows your work there, not in the chat; the plugin's hooks report this session, your part is the tasks and telling the user.

Everything goes through `hq`. `hq help <command>` gives its options, an example and its `--json` shape; a command or flag it doesn't list doesn't exist.

## The rule

- **`doing` the moment work starts**, before the first edit or investigation; each subtask too, as you start it: the parent's doing never covers them.
- **Finished, waiting on the user** (a PR to review or merge, a page to read, a choice, an app to restart, something to try): Status says what changed, the checklist is ticked, it stays `doing`, and `hq ping` says what to check. The user moves it to `done`.
- **Finished, nothing left for the user** (merged, deployed and checked by you; a chore; a subtask whose parent they'll review): tick its Done when, then `hq task move T-n done`.
- **Every wait on the user reaches them**: a turn that leaves this session waiting ends with AskUserQuestion when they decide, `hq ping` when they have to do something. Never text alone. A Worker tells its leader instead.
- **New tasks are todo.** `--status backlog` only when the user says Backlog, or later.

## Taking a task

When the user hands you one ("do T-12 and its subtasks"):

1. Read it: `hq task show T-12 --deep`. The open subtasks are your queue.
2. Take it: `hq task move T-12 doing`. This session is then on it and everything under it; a tick, an edit or a link doesn't put it there.
3. Move each subtask to doing as you start it.
4. The user edits the task and adds subtasks while you work: `hq task show T-12 --brief` between pieces and before you finish, and take the new ones in.

No task yet? `hq ctx` shows this session's tasks and what is doing in its project. Reuse one that covers the work; else, when it's worth a row of its own (below), create it doing: `hq task add "Dedup layers on push" --project Registry --status doing`.

## The description

One tidy document the user reads in HQ and Obsidian, saying where things stand now, never a log of dated notes:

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

The goal and why first. **Done when**: ticked as each item is done and verified. **Status**: a few lines rewritten at each milestone. **Decisions**: what was chosen and why, when it matters later. Leave out an empty section; keep what the user wrote. Change one part at a time:

```
hq task tick T-12 "The canary stays"            # the item that starts so; --untick
hq task edit T-12 --section Status --body -     # replaces that section, or adds it; --clear takes it out
hq task edit T-12 --replace "until 14:30" --with "until 15:00"
```

`--body -` alone replaces the whole description and is refused when the user changed it since you read it: read it again (`--body`) and redo the change. PRs, files and other tasks go through `hq task link`, not into the text.

## Fields and the tree

The tree is the user's map of the work: few tasks, each one they'd want to see on its own. A step, a finding or a follow-up is a line in a description. A bug found while working is the exception: a task right away, under the story being worked on (`--parent`), not fixed unasked.

- **Titles**: a few words saying what it delivers. No status, dates, keys or explanations.
- **Status**: `backlog`, `todo`, `doing`, `done`, at any level; there is no review status. A status moves nothing in the list; `--after`, `--before`, `--first`, `--last` place a task, as a drag does.
- **Project**: the product or area. A top-level task you create always gets one (`--project`; reuse one from `hq ls projects`); a subtask takes its parent's. When `hq ping` or `hq ctx` says this session's project is hidden, the user sees neither its card nor its pings: say so in the chat. `hq project …` only when the user asks.
- **Tags**: optional, for what cuts across projects (`perf`, `security`).
- **Blocked**, unasked, the moment a task can't move without someone: `hq task block T-n "Merge #418"`, the reason saying who and what ("Decide: keep the old scope?", "Storage team reviews #92"); then `hq ping` when it waits on the user. `hq task unblock T-n` once it moves.
- **Blocked by**, unasked, when it can't go on until another task is done: `hq task link T-n --blocked-by T-m`; **After**, an order without a hard wait: `--after T-m`. Before picking the next task, `hq task show` the story's top task: its Ready line says what can start.

## Links

What the work makes or uses (a PR, a Slack thread, a file, an artifact, a page) is linked to its task the moment it appears: `hq task link T-12 <url | T-34 | note name>`; `hq task unlink` takes the same. A PR goes on the task it delivers and only that one. Notes from `hq file new` and artifacts you publish link themselves (the `hq-files` skill).

## Telling the user

Nothing notifies when a turn ends:

- **A decision that needs them now** (a plan to approve, a choice, "should I start?"): AskUserQuestion, every open question in one call (up to 4), your recommendation first. A Worker asks its leader instead.
- **`hq ping "…" --task T-12`** for every other wait: work ready to check, a PR to review or merge, an app to restart, something to try, a front run that needs them away, a screen to unlock. What's ready, then what to do: `hq ping "Retry budget ready to check: the canary is green. Merge #418 if eu-west looks fine."` "Ping me" means this, sent when the result is there, not at every turn end. A new ping replaces your unread one: say everything that still holds. `hq ping --clear` takes back one that no longer holds.
- **News that needs nothing from them**: the task's Status. HQ keeps no updates.
- **`hq remind "…" --at "tomorrow 9:00"`**: when the user asks to be reminded, or a follow-up needs them later. `hq reminder done <id>` or `hq reminder delete <id>`; the id starts the line `remind` printed.

## Asking the user

They answer your AskUserQuestion, plan and permission prompts in HQ as well as in your terminal; HQ draws them as markdown. Put a table or a Mermaid diagram in a question or plan when it says more than a sentence, and code or a sketch in an option's preview to compare options. Labels of a few words, the recommended one first with "(Recommended)", each description saying what it means for the user; a header of 12 characters at most.

## Commands

```
hq ctx [--all]                       # this session's role, leader, tasks, sessions and files
hq ls tasks [--backlog] [--search words] [--project p] | sessions | prs | files [--search words] | artifacts [--search words] | projects | reminders | roles
hq task show T-12 [--deep|--brief|--body]
hq task add "Title" [--project p] [--parent T-12] [--status doing|backlog] [--link url] [-q]
hq task move T-12 backlog|todo|doing|done [--after T-34]
hq task edit T-12 [--title t] [--section S --body -] [--replace "old" --with "new"] [--project p] [--add-tag t] [--parent T-34]
hq task delete|archive T-12          # only when the user asks
hq task history T-12                 # a change gone wrong: task undo T-12 --yes puts it back
```

A cut list ends with a line like `50 of 112: --limit 200`; `--json` has every field.

## Rules

- Change tasks only through `hq`; never edit HQ's store or its vault folder.
- Any task can be changed. One this session isn't on, nor its leader, changes all the same, and `hq` adds a note naming who works on it: check the key, then tell that session or your leader, take it (`task move T-12 doing`), or put it back (`hq task undo T-12 --yes`).

## Sessions you start

`hq session new "T-12 Short name" --task T-12` starts a Claude session on the task in a tab of your Ghostty window (`--cwd`, `--pr <url>`, `--role Worker` from `hq ls roles`, `--model`, `--effort`). It sits under you and reports to you; its message wakes you: answer with SendMessage, to its name. `hq ctx` lists your sessions. One that shows "Didn't start" in a minute: `hq session close` it and start it again; "Not reporting": its Claude runs without HQ's hooks, tell the user.

When one has finished, `hq session close <session>` (`--force` only once you've checked its background tasks aren't needed); `hq session resume` reopens it. Before giving it unrelated work, `hq session clear <session>` (/clear: same card, new id, which the command prints), then `hq session edit <session> --name "T-14 Short name"`. These act only on your sessions; when another Claude runs in that terminal they fail, naming who: do it there yourself.

**A handoff**, when the user asks to take a task to a new conversation: make its description the handoff (what's done, the decisions, what's left, the next step), then `hq session new "T-12 Short name" --task T-12 --beside`. Tell the user, and leave the task to it.
