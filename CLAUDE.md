# hq

Native macOS app (SwiftUI, AppKit where needed) that runs the user's day with Claude Code: a one-page cockpit with sessions and their faces, pull requests, and tasks with their Backlog as one outline; files, artifacts and everything else open in a sheet over it. Read `PLAN.md` before changing architecture, `DESIGN.md` before touching any view, and `ITERATION.md` when an iteration starts and before each release.

## Rules

- hq never owns a terminal. Sessions run in Ghostty; hq focuses or opens them through AppleScript.
- Tasks and files are notes in the Obsidian vault and stay the source of truth. hq writes only the front matter keys it owns.
- The app is the only writer of its store. The CLI and hooks go through its socket.
- `hq hook` always exits 0, fast, and never opens the app.
- Claude Code's transcript format is internal: read it best effort, never depend on it.
- Views use DesignKit tokens and parts only: no raw colors, radii, durations, fonts or SF Symbol names outside `Sources/HQ/DesignKit/`.
- The pointer is the arrow over every button, menu, icon, face, chip and row, as macOS does; the pointing hand only over a link in text (`LinkText`, table cells). `tools/code-lint.sh` enforces it.
- The iteration's branch lives in this checkout. A long task builds beside the others in a git worktree its Leader makes (`~/self/_wt/hq-<name>`, a branch from the iteration's, merged back by the Leader; 2026-12-01, Co), with a build folder, test copy and `/tmp` files of its own on every command: `HQ_RUN=<name>` sets them all (`tools/lib.zsh`: `HQ_BUILD_DIR`, `HQ_DEV_APP` and `HQ_APP`, `SELFTEST_RUN`, `UITEST_RUN`, `PERF_RUN`, `SNAP_DIR`, each still its own override), and HQKit's tests take `--scratch-path ~/Library/Developer/HQ/kit-build-<name>`. `tools/check.sh` runs in this checkout only, one at a time. A session that wasn't given a worktree checks `hq ls sessions --here` and `git status` before changing anything: if the tree has changes that aren't its own or its Leader's, it stops and says so.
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

1. **Look first.** How two or three of the best native apps do the same thing (Apple's own, then Things, Linear, Raycast…), and what DESIGN.md already says. A new surface gets a plan (an HQ file) and, when it's a new screen or a new way to act, a mockup artifact the user reviews before the build.
2. **Siblings match.** List the parts that do the same job elsewhere: task, PR, file, artifact and notification rows; link chips; faces on cards, rows and chips; header controls; pickers; empty states. Use their DesignKit part and change them together, never one kind alone (DESIGN.md §1.9).
3. **Menus and headers follow their rules**: a new menu item follows DESIGN.md §18 Context menus, a new header control §8 Header bar; a change to either rule is asked of Co first.
4. **Interactions follow the table** in DESIGN.md §18: what a click, double-click, right-click and key do on each kind of element. Change the table first, then the code.
5. **Less on screen.** At rest a row shows what tells its story; actions show under the pointer or when selected. Read DESIGN.md §19 (what was removed and why) before adding a control. A feature whose use isn't clear is a question for the user, not a build: they'd rather remove it.
6. **Every state works.** Nothing dimmed and inert; every item has its actions in every state, and its whole text readable somewhere (selected, tooltip, modal).
7. **A control that already moved twice**: show two or three options before moving it again (the description toggle moved seven times).
8. **Check it as the user sees it**: the snapshots at 1504 pt light and dark, and 756 pt light; rows with their optional parts missing and their longest values; real clicks for an interaction (ITERATION.md, Release).

## Fixing a bug

- Fix the class, not the instance: find every place with the same pattern (all faces, all rows, all AppKit views hosted the same way, all buttons) and list them in the task's Done when.
- Add a check that fails on the code before the fix: a UI check for an interaction, the self-test for the model, `swift test` for HQKit.
- Not reproduced: say so. Ship a log line on the path and an invariant check that would catch it, and keep the task open until it's seen fixed.
- A task is finished when it works as the user will use it: a real click where the bug was a click, their zoom where it was drawing.

## Docs move with the code

In the same commit as the change: DESIGN.md (how it looks and acts; a decision with its date), PLAN.md (model, architecture, the CLI), README.md (what a user sees), the skills and `hq help` (how sessions use it), the menus and Settings › Keys for a shortcut. A removed feature adds its names to `tools/docs-lint.sh`'s retired list and a line to DESIGN.md §19. `tools/docs-lint.sh` checks commands and retired names; grep the docs for the rest.

## Build and check

bama's template conventions. Its plugin is installed for this checkout (`claude plugin install bama@bama --scope local`; `check.sh` warns when it isn't); a session started without its skills reads them in `~/.claude/plugins/cache/bama/bama/<version>/skills/`:

- **`tools/check.sh` is the gate**: the test copy's release build, HQKit's tests, the grid, perf, io and docs lints, its own flow (`tools/check-flow.sh`: a run whose snapshots fail still ends with its summary, T-1042), the self-test, the UI test, snapshots and their layout, side by side (so the UI test's clock bounds get half again, as on a debug build: `UITEST_BESIDE`), with a summary of what passed and every failed check by name. 2 minutes at most, build included, counted once it holds the test lock: a slower run fails (`FAIL time`), or warns when a quarter of the cores were busy outside it (`WARN time`, naming the load), and its step times say which grew; `--fast` builds debug (seconds after an edit) while you work; `--release` adds the perf budgets (launch included), beside the tests, and writes the stamp `./build.sh` needs to install. Run it in full once a feature is done, before saying it works, and read its summary (while developing, only the checks the change touches: ITERATION.md, Each task): never judge a check through `| tail` or `| grep`, which hide its exit code. A line the outline writes to outline.log fails it: a defect found at run time (a check that makes one on purpose names it in `AppLog.expected`). A compiler warning in the build fails it (`FAIL warnings`, each listed): fix it at its cause. Its WARN lines count: checks gone since the last green run, a check that failed in two of the last 20 full runs (the tally, `~/Library/Developer/HQ/gate-failures.tsv`: a flake fixed the day it starts), a crash report, the run using over a quarter of the cores on average (`WARN cpu`; TOTAL says how many it used). It has the machine to itself (`tools/lock.zsh`, 2026-12-03, T-993): it waits for the test runs and builds going on, and while it runs `build.sh --dev`, `uitest.sh`, `selftest.sh`, `snap.sh`, `perf.sh` and `launch.sh` wait for it, each saying what it waits for.
- `./build.sh --dev [--debug]` installs the test copy (`~/Library/Developer/HQ/HQ.app`) that the tools run; its release build compiles file by file and incrementally (in `gate-build`), at nice 10 (a build never runs under `taskpolicy -b`: on the efficiency cores alone it takes 9 times as long), the user's HQ as one whole module. `./build.sh` installs the user's `/Applications/HQ.app` and links `~/.local/bin/hq`: only for a release (ITERATION.md), then tell the user to restart HQ. Never quit or restart their HQ yourself. Trust `build.sh` over SourceKit's diagnostics, which go stale for this package.
- `tools/snap.sh` writes light and dark PNGs of every screen to `/tmp/HQ-shots/` as `<page>-<width>-<mode>.png`: 1504 pt light and dark, 756 pt light (dark has no layout of its own: `SNAP_756_DARK=1` draws it; 2026-12-03, T-1037), in six passes side by side (`SNAP_PARTS`), Settings in each mode's first 1504 pass. Look at every one you touched. `SNAP_ORDER=1` adds 1504 light in one pass and fails a page drawn otherwise after the page before it: a page's setup leaves nothing to the next; the gate runs it. `APP_SNAPSHOT_PAGES=a,b`, `APP_SNAPSHOT_MODES=dark`, `APP_KIT_GALLERY=1` (the parts gallery), `APP_DEBUG_TOOLBAR=1`. Glass and toolbar color are judged only on foreground captures.
- `tools/selftest.sh` (the model), `tools/uitest.sh` (real clicks and keys into test copies: every group in six shards side by side, packed by the last run's group times, a WARN when one drifts long; `UITEST_ONLY=group` runs one copy, `UITEST_REPEAT=5` five in a row under load), `swift test --package-path HQKit` (HQKit is its own package: a second, no app build), `tools/grid-lint.sh`, `tools/perf-lint.sh`, `tools/io-lint.sh` (no disk read or wait on the main thread), `tools/docs-lint.sh`, `swift tools/check-layout.swift /tmp/HQ-shots/*-layout.json`, `tools/crash.sh` (the newest crash report's stack).
  - All run beside the user's HQ and in the background: a test copy has no Dock icon, keeps its window behind the user's and never takes the focus; a session runs no standalone AppKit or WebKit harness: a binary that calls NSApplication.run() from a shell activates itself at launch and takes the focus, even as an accessory ordered back on the second screen; a fix is proven in a test copy's UI check. No run sets `HQ_ONE_SCREEN` or `HQ_FOREGROUND` without the user's yes (T-1004). Snapshots then show an inactive window, and real table clicks SKIP; a check of window pixels SKIPs while the screen is locked, asleep or under its screen saver, its captures failing and web pages drawn blank (`UITest.skipHidden`), and `snap.sh` ends with one `WARN  locked` naming the snapshots whose web page drew blank. `HQ_FOREGROUND=1` runs them in front, only when the user is away or says yes, and refuses a locked screen. Where posted events never reach (the pointer hover follows, a toolbar popover's rows, AppKit's drag session), a front run moves the system's own mouse (`Driver.withRealMouse`): the test copy needs System Settings › Privacy & Security › Device Control and Data Access once (ITERATION.md, Release), else those checks skip and say so; each skips too when another window covers the point, and the pointer goes back where it was.
  - A test copy has its own bundle id (`io.github.co42.hq.dev`): a launch by id never picks it, and without `APP_STORE` it refuses to start (`~/Library/Logs/HQ/launch.log` says from where). It has its own preferences, emptied at launch and kept beside its store in /tmp (`Prefs`), its own store, vault and log, and no motion (`Motion.still`; the `storyFlow` group keeps it). A watchdog stops one that stays silent 45 s and writes its main thread's stack into its log.
  - A test copy's window opens on the user's second screen when one is connected, narrowed and shortened to fit it (snapshots there show a page's top 950 pt), and lets real clicks through to their windows. `HQ_ONE_SCREEN=1` places it as on one screen, behind theirs; a capture that fails there says why in its log line. Test runs never reach Ghostty: they record the calls in `ghosttyLog`.
  - UI checks: each group starts on the same seed (`scenario`), adds what it needs and passes alone or in any shard; `check` waits until its condition holds, `settle()` until the windows hold still (before a check that something did *not* happen), a click until its anchor shows (a missing one fails); anchors cost no view of their own under `.uiTestAnchors()`, so every SwiftUI root AppKit hosts (a row, a card, the modal) and every `ScrollView`'s content gets one: an anchor outside any makes a view of its own and the perf checks measure a heavier copy, and one in a scroll view its group spans neither scrolls into view nor clips (T-967); `wait` only for what is measured in time; look a row's cell up again after every action; a check's condition looks up what it judges (a value read before the check never changes while it polls); a flaky check is fixed at its cause, never retried around; a perf check judges the work: the main thread's instructions (`ThreadWork`, `Stall.work`), which no load beside changes, a median with margin, the clock only a loose bound, and it fails when the work doubles (T-993).
- `tools/perf.sh` measures a test copy at rest on copies of the user's store and vault (`PERF_BUSY=10`, `PERF_STATES=1`, `PERF_SAMPLE=<file>`, `PERF_OPEN=<note title>`: opens, scrolls and closes that note in rounds, its times in `perf open` lines); `tools/launch.sh` traces a launch's memory and timing. `tools/perf.sh --check` holds the seed to budgets: part of `check.sh --release`.
- The plugin has the app's version: `plugin.json` has none, `build.sh` writes it into the bundled copy, and `./build.sh` runs its installer (`tools/install-plugin.sh`, as Setup › Install does), which updates the plugin when the installed version differs and reinstalls it when its files changed at the same version (T-952). A change under `plugin/` reaches sessions started after that install; sessions already running keep the old skills.
- Snapshots, seed data and the self-test only run with `APP_STORE` in `/tmp`. Never touch the real store or the real vault in tests: `HQ_VAULT` points them at a copy.

## Shell traps seen here

- No heredocs: write the file with Write or `printf`; `git commit -F <file>`.
- zsh: noclobber (`>|` to overwrite), no word splitting of `$var` (use arrays), quote globs.
- Text with non-ASCII characters (›, ·, curly quotes) is edited with the Edit tool; perl and sed only with ASCII patterns, then `git diff --stat`: a wide character makes perl re-encode the whole file.
- perl `s|…|…|` with `\|` in the pattern: the escaped delimiter becomes alternation and the text lands at the top of the file. Use `s{…}{…}` or `s/…/…/`.
- No command that waits on stdin with nothing to read (`cat > file`, `python3 -`).
- `sips --cropOffset` crops from the center.

## Track this work in HQ

Working on HQ, use HQ for the work itself, so it gets used daily. Keep this session in the HQ folder, the work as tasks (`hq` skill), and plans and reports as files (`hq-files` skill). Note what was awkward with the CLI or the skills, and fix it.

bama skills to use: `mac-design`, `design-system`, `layout-grid`, `ux-design`, `swift-swiftui`, `os-integrations`, `agent-cli`, `performance`, `build-and-verify`, `test-mac-app`, `app-icon`. Not its `clone`, `research`, `user-stories` or `improve-loop` flows: the work lives in HQ's tasks, iteration by iteration.
