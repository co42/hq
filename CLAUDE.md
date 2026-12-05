# hq

Native macOS app (SwiftUI, AppKit where needed) that runs the user's day with Claude Code: a one-page cockpit with sessions and their faces, pull requests, and tasks with their Backlog as one outline; files, artifacts and everything else open in a sheet over it.

## What to read

Read what your change touches, not every doc:

| Before you | Read |
|---|---|
| add a file, move code, reach outside the app | [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) |
| change the model, a command or an integration | its section of [PLAN.md](PLAN.md) |
| touch a view | [DESIGN.md](DESIGN.md) (the index and §1 principles), then the area file it names, and §18's rows for the elements you change |
| write or change a check | [docs/TESTING.md](docs/TESTING.md) |
| start an iteration, refactor, release | [ITERATION.md](ITERATION.md) |

## Rules

- hq never owns a terminal. Sessions run in Ghostty; hq focuses or opens them through AppleScript.
- Tasks and files are notes in the Obsidian vault and stay the source of truth. hq writes only the front matter keys it owns.
- The app is the only writer of its store. The CLI and hooks go through its socket.
- `hq hook` always exits 0, fast, and never opens the app.
- Claude Code's transcript format is internal: read it best effort, never depend on it.
- Views use DesignKit tokens and parts only: no raw colors, radii, durations, fonts or SF Symbol names outside `Sources/HQCore/DesignKit/`.
- The pointer is the arrow over every button, menu, icon, face, chip and row, as macOS does; the pointing hand only over a link in text (`LinkText`, table cells). `tools/lint.pl` enforces it.
- The iteration's branch lives in this checkout. A long task builds beside the others in a git worktree its Leader makes (`~/self/_wt/hq-<name>`, a branch from the iteration's, merged back by the Leader; 2026-12-01, Co), with a build folder, test copy and `/tmp` files of its own: `HQ_RUN=<name>` on every command, and `--scratch-path ~/Library/Developer/HQ/kit-build-<name>` for HQKit's tests (docs/TESTING.md). `tools/check.sh` runs in this checkout only, one at a time. A session that wasn't given a worktree checks `hq ls sessions --here` and `git status` before changing anything: if the tree has changes that aren't its own or its Leader's, it stops and says so.
- macOS 27 only (2026-11-05): use any macOS 27 API, no back compatibility. Keep it simple: no feature, setting or abstraction the plan doesn't ask for.
- The repo is public: no employer, colleague or other personal detail in code, docs or commits.

## Working with the user

- A question gets an answer, not a change ("answer no fix"). Act once they say so.
- Do what was asked, no more: fix the data when they ask to fix data, not the app; add no task they didn't ask for, except a bug you find: it becomes a task right away, under the story being worked on (a Worker tells its leader), and is not fixed unasked.
- A question to them says what it means for them, in their words: never a type, a flag or an internal name they'd have to look up. Ask every open decision at once, each with your recommendation.
- They add subtasks and edit the task while you work: `hq task show` between pieces and take the new ones in.
- Time-box: before a hunt that takes more than a few builds (a perf bisect, profiling rounds), say what you found, what's left and whether it's worth it, and let them choose (T-260).
- They work beside your runs: tests stay in the background; a front run needs their OK, with every check in one run.
- Their setup, which the test copy doesn't have: Reduce Motion on (HQ ignores it), a view zoom of about 1.15, about 1200 pt of content on their half screen, a second screen for test windows. They use the UI; the `hq` command is for sessions.

## Building a UI change

Most of what the user sent back in v1–v9 was one of these. Settle them before writing the view:

1. **Look first.** How two or three of the best native apps do the same thing (Apple's own, then Things, Linear, Raycast…), and what the view's DESIGN.md area already says. A new surface gets a plan (an HQ file) and, when it's a new screen or a new way to act, a mockup artifact the user reviews before the build.
2. **Siblings match.** List the parts that do the same job elsewhere: task, PR, file, artifact and reminder rows; link chips; faces on cards, rows and chips; header controls; pickers; empty states. Use their DesignKit part and change them together, never one kind alone (DESIGN.md §1.9).
3. **Menus and headers follow their rules**: a new menu item follows DESIGN.md §18 Context menus, a new header control §8 Header bar; a change to either rule is asked of Co first.
4. **Interactions follow the table** in DESIGN.md §18: what a click, double-click, right-click and key do on each kind of element. Change the table first, then the code.
5. **Less on screen.** At rest a row shows what tells its story; actions show under the pointer or when selected. Read DESIGN.md §19 (what was removed and why, in docs/DESIGN-HISTORY.md) before adding a control. A feature whose use isn't clear is a question for the user, not a build: they'd rather remove it.
6. **Every state works.** Nothing dimmed and inert; every item has its actions in every state, and its whole text readable somewhere (selected, tooltip, modal).
7. **A control that already moved twice**: show two or three options before moving it again (the description toggle moved seven times).
8. **Check it as the user sees it**: the snapshots at 1504 pt light and dark, and 756 pt light; rows with their optional parts missing and their longest values; real clicks for an interaction (ITERATION.md, Release).

## Fixing a bug

- Fix the class, not the instance: find every place with the same pattern (all faces, all rows, all AppKit views hosted the same way, all buttons) and list them in the task's Done when.
- Add a check that fails on the code before the fix: a UI check for an interaction, the self-test for the model, `swift test` for HQKit.
- Not reproduced: say so. Ship a log line on the path and an invariant check that would catch it, and keep the task open until it's seen fixed.
- A task is finished when it works as the user will use it: a real click where the bug was a click, their zoom where it was drawing.

## Docs move with the code

In the same commit as the change:

- how it looks and acts: its DESIGN.md area file, saying how HQ is now (a rule Co set keeps its "(date, Co)"), and its decision as one line under its § in docs/DESIGN-HISTORY.md (the rule, its date and key, at most a clause of why);
- the model and the CLI: PLAN.md; the structure, a layer rule or a seam: docs/ARCHITECTURE.md; a tool or a check's rules: docs/TESTING.md;
- what a user sees: README.md; how sessions use it: the skills and `hq help`; a shortcut: the menus and Settings › Keys.

A removed feature adds a line to DESIGN.md §19 and its names to §19's Retired names table. `tools/docs-lint.sh` checks the commands, the retired names, and that every path, type, variable, § reference and link a doc names exists; grep the docs for the rest.

## Leave it cleaner

Co, 2026-12-05: each iteration refactors what's needed, so the project gets cleaner and more stable.

- **Each task** leaves what it touched cleaner, in its own files: dead code out, a second home of the same rule merged into one, T-keys and dates out of the comments it touches, its docs cut to what's true now. A bigger refactor becomes a task under the story (a Worker tells its leader), never done unasked.
- **Each iteration** has a refactor pass of its own, guided by an architecture check-in: ITERATION.md, Refactor.

## Build and check

How each tool works, its variables and how to write a check: [docs/TESTING.md](docs/TESTING.md). The musts:

- **`tools/check.sh` is the gate**, 2 minutes at most: run it in full once a feature is done, before saying it works, and read its summary (`tools/gate-report.sh`), never through `| tail` or `| grep`, which hide its exit code. While developing, only the checks the change touches (ITERATION.md, Each task). Its WARN lines count; a compiler warning or a line in outline.log fails it. It runs in this checkout only, one at a time, with the machine to itself (`tools/lock.zsh`, 2026-12-03, T-993).
- `./build.sh --dev [--debug]` installs the test copy the tools run. `./build.sh` installs the user's `/Applications/HQ.app`: only for a release (ITERATION.md), then tell the user to restart HQ. Never quit or restart their HQ yourself. Trust `build.sh` over SourceKit's diagnostics.
- Every check runs beside the user's HQ, in the background: no run sets `HQ_ONE_SCREEN` or `HQ_FOREGROUND` without the user's yes (T-1004), and a session runs no standalone AppKit or WebKit harness: a fix is proven in a test copy's UI check.
- Snapshots, seed data and the self-test only run with `APP_STORE` in `/tmp`. Never touch the real store or the real vault in tests: `HQ_VAULT` points them at a copy.
- Look at every snapshot you touched (`tools/snap.sh`).
- A flaky check is fixed at its cause, never retried around; a perf check judges the main thread's work, not the clock (2026-12-03, T-993).

## Shell traps seen here

- No heredocs: write the file with Write or `printf`; `git commit -F <file>`.
- zsh: noclobber (`>|` to overwrite), no word splitting of `$var` (use arrays), quote globs.
- Text with non-ASCII characters (›, ·, curly quotes) is edited with the Edit tool; perl and sed only with ASCII patterns, then `git diff --stat`: a wide character makes perl re-encode the whole file.
- perl `s|…|…|` with `\|` in the pattern: the escaped delimiter becomes alternation and the text lands at the top of the file. Use `s{…}{…}` or `s/…/…/`.
- No command that waits on stdin with nothing to read (`cat > file`, `python3 -`).
- `sips --cropOffset` crops from the center.

## Track this work in HQ

Working on HQ, use HQ for the work itself, so it gets used daily. Keep this session in the HQ folder, the work as tasks (`hq` skill), and plans and reports as files (`hq-files` skill). Note what was awkward with the CLI or the skills, and fix it.

bama's plugin is installed for this checkout (`claude plugin install bama@bama --scope local`; `check.sh` warns when it isn't); a session started without its skills reads them in `~/.claude/plugins/cache/bama/bama/<version>/skills/`. Its skills to use: `mac-design`, `design-system`, `layout-grid`, `ux-design`, `swift-swiftui`, `os-integrations`, `agent-cli`, `performance`, `build-and-verify`, `test-mac-app`, `app-icon`, and `improve-architecture` for the refactor pass. Not its `clone`, `research`, `user-stories` or `improve-loop` flows: the work lives in HQ's tasks, iteration by iteration.
