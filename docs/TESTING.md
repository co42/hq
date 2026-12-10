# HQ — testing

How HQ is built and checked: the gate, test copies, every tool and its variables, and how to write a check. The rules every session follows are in [CLAUDE.md](../CLAUDE.md), Build and check; the iteration's steps in [ITERATION.md](../ITERATION.md). The tools keep bama's template conventions; a session started without bama's skills reads them in `~/.claude/plugins/cache/bama/bama/<version>/skills/` (`check.sh` warns when the plugin isn't installed for this checkout).

## The gate: `tools/check.sh`

- **What it runs**, side by side: the test copy's release build, HQKit's tests, the code and docs lints, the self-test, the UI test, snapshots and their layout. The UI test's waits and clock bounds get half again, as on a debug build (`UITEST_SLOWDOWN`). `--release` adds the perf budgets (launch included) beside the tests, and writes the stamp `./build.sh` needs to install. `--fast` builds debug (seconds after an edit) while you work.
- **Its summary**: what passed, every failed check by name, how many checks judged and how many the background run skipped (`CHECKS`). `tools/gate-report.sh` prints it from the logs folder, `/tmp/HQ-check`. Read the summary: never judge a check through `| tail` or `| grep`, which hide its exit code.
- **Time**: 2 minutes at most, build included, counted once it holds the test lock. A slower run fails (`FAIL time`), or warns when a quarter of the cores were busy outside it (`WARN time`, naming the load); its step times say which grew.
- **A clean build** when it's needed: when the code since its last build adds, removes or changes a stored member or an enum case (`tools/stored-changed.pl`), or it has no record of it, it builds the app's module from scratch and says why first (`CLEAN build`): an incremental build leaves a file that only names that type on its old layout (HQKit's types aren't covered). `build.sh` does it on every build, `--dev` included, against the sources its build folder last built (`stored_guard` in tools/lib.zsh).
- **It fails on**:
  - a line the outline writes to outline.log: a defect found at run time (a check that makes one on purpose names it in `AppLog.expected`);
  - a compiler warning in the build (`FAIL warnings`, each listed): fix it at its cause.
- **Its WARN lines count**:
  - checks gone since the last green run;
  - a check that failed in two of the last 20 full runs (the tally, `~/Library/Developer/HQ/gate-failures.tsv`): a flake, fixed the day it starts;
  - a crash report;
  - the run using over a quarter of the cores on average (`WARN cpu`; TOTAL says how many it used).
- **The machine to itself** (`tools/lock.zsh`, 2026-12-03): it waits for the test runs and builds going on, and while it runs, `build.sh --dev`, `uitest.sh`, `selftest.sh`, `snap.sh`, `perf.sh` and `launch.sh` wait for it, each saying what it waits for. It runs in the main checkout only, one at a time.

## Builds

- `./build.sh --dev [--debug]` installs the test copy (`~/Library/Developer/HQ/HQ.app`) the tools run. Its release build compiles file by file and incrementally (in `gate-build`), at nice 10: a build never runs under `taskpolicy -b`, where on the efficiency cores alone it takes 9 times as long.
- `./build.sh` builds the user's HQ as one whole module, installs `/Applications/HQ.app`, links `~/.local/bin/hq` and runs the plugin's installer (`tools/install-plugin.sh`): only for a release (ITERATION.md). Trust `build.sh` over SourceKit's diagnostics, which go stale for this package.
- **The plugin** has the app's version: `plugin.json` has none, `build.sh` writes it into the bundled copy. The installer updates the plugin when the installed version differs and reinstalls it when its files changed at the same version. A change under `plugin/` reaches sessions started after that install; sessions already running keep the old skills.

## A run beside the others: `HQ_RUN`

A long task builds in its own worktree (CLAUDE.md, Rules). `HQ_RUN=<name>` on every command gives it a build folder, test copy and `/tmp` files of its own (`tools/lib.zsh`): `HQ_BUILD_DIR`, `HQ_DEV_APP` and `HQ_APP`, `SELFTEST_RUN` (`self-<name>`), `UITEST_RUN` (`ui-<name>`), `PERF_RUN` (`perf-<name>`), `SNAP_DIR`, each still its own override. HQKit's tests take `--scratch-path ~/Library/Developer/HQ/kit-build-<name>`.

## Test copies

- **Beside the user's HQ, in the background**: a test copy has no Dock icon, keeps its window behind the user's and never takes the focus. A session runs no standalone AppKit or WebKit harness: a binary that calls `NSApplication.run()` from a shell activates itself at launch and takes the focus, even as an accessory ordered back on the second screen. A fix is proven in a test copy's UI check.
- **Never without the user's yes**: `HQ_ONE_SCREEN` or `HQ_FOREGROUND` on any run. Snapshots then show an inactive window, and a click that reaches no table there SKIPs, saying why (`tableCheck`). A check of window pixels SKIPs while the screen is locked, asleep or under its screen saver, where captures fail and web pages draw blank (`UITest.skipHidden`); `snap.sh` ends with one `WARN  locked` naming the snapshots whose web page drew blank.
- **In front**: `HQ_FOREGROUND=1` runs them in front, only when the user is away or says yes, and refuses a locked screen. Where posted events never reach (the pointer hover follows, a toolbar popover's rows, AppKit's drag session), a front run moves the system's own mouse (`Driver.withRealMouse`): the test copy needs System Settings › Privacy & Security › Device Control and Data Access once (ITERATION.md, Release), else those checks skip and say so; each skips too when another window covers the point, and the pointer goes back where it was.
- **Its own everything**: its bundle id (`io.github.co42.hq.dev`), so a launch by id never picks it, and without `APP_STORE` it refuses to start (`~/Library/Logs/HQ/launch.log` says from where). Its own preferences, emptied at launch and kept beside its store in /tmp (`Prefs`); its own store (its folder `<store>.d` emptied before each run: `store_reset`; the seed fails on a store that wasn't), vault and log; no motion (`Motion.still`; the `storyFlow` group keeps it): no slide or fade, and the faces upright and the glows at rest, so two captures of a page match. A watchdog stops one that stays silent 45 s and writes its main thread's stack into its log.
- **Its window** opens on the user's second screen when one is connected, narrowed and shortened to fit it (snapshots there show a page's top 950 pt), and lets real clicks through to their windows. Not on a desktop of its own: bound to one (Dock's Assign To), its window takes the user there as it opens (tried and dropped, 2026-12-04). `HQ_ONE_SCREEN=1` places it as on one screen, behind theirs; a capture that fails there says why in its log line.
- **Never the real world**: test runs never reach Ghostty (they record the calls in `ghosttyLog`), GitHub (`HQ_GITHUB=fixtures`) or Slack. Snapshots, seed data and the self-test only run with `APP_STORE` in `/tmp`; `HQ_VAULT` points them at a copy of a vault. Never touch the real store or the real vault in tests.
- **Results**: each test copy writes what it judged to `$APP_STORE.results.tsv` (`TestResults`: `PASS|FAIL|SKIP name detail`, `GROUP`, `METRIC`, `LOG`, and `END harness` once it finished). The tools judge by those files, never by the logs. A copy without its END line fails as one that ended early, one whose END names another tool's harness as one that shared its store with another run. `HQ_RESULTS=<file>` gathers a tool's copies into one (the gate, a file per step).

## The tools

| Tool | Does | Variables |
|---|---|---|
| `tools/selftest.sh` | the model, on the seed: its sections in a table, each timed in a `SECTION` line and reset after it, `LEFT` naming what it left; a section that leaves the seed's files gone fails by name (the scratch vault holds them) | `SELFTEST_ONLY=a,b` runs those alone |
| `tools/uitest.sh` | real clicks and keys into test copies: every group in six shards side by side, packed by the last run's group times, a WARN when one drifts long | `UITEST_ONLY=group` one copy; `UITEST_REPEAT=5` five in a row under load, each run's skips and failures printed and its results kept in `/tmp/HQ-<run>.results-<n>.tsv`; a perf check's measure on its PASS line (`measured`); `UITEST_VERBOSE=1` logs where each click lands; `UITEST_TIMES=1` each check slower than half a second; `HQ_MOTION=1` keeps the motion on; `UITEST_SHARDS` |
| `swift test --package-path HQKit` | HQKit's tests: a second, no app build | `--scratch-path` with `HQ_RUN` |
| `tools/snap.sh` | light and dark PNGs of every screen to `/tmp/HQ-shots/` as `<page>-<width>-<mode>.png`: 1504 pt light and dark, 756 pt light, in six passes side by side (`SNAP_PARTS`), Settings in each mode's first 1504 pass (below) | `SNAP_756_DARK=1` draws 756 dark (dark has no layout of its own; 2026-12-03, Co); `SNAP_ORDER=1`; `APP_SNAPSHOT_PAGES=a,b`; `APP_SNAPSHOT_MODES=dark`; `APP_SNAPSHOT_WIDTHS=1200,756` (other widths, as the user's half screen); `APP_SNAPSHOT_THEME=synthwave` every page and Settings in that theme, with a `SNAP_DIR` of its own (a change's look there; the gate keeps the `-synthwave` pages, `modal-review-synthwave` among them); `SNAP_PASSES=1` one process, one pass after another; `APP_KIT_GALLERY=1` the parts gallery (`faces`, `people`, `animals`, `props`); `APP_DEBUG_TOOLBAR=1` |
| `tools/shots.sh layout /tmp/HQ-shots/*-layout.json` | the snapshots' layout probes: the grid on screen, contrast on drawn pixels, each Synthwave page as tall as Slate's; `shots.sh order` the order check | |
| `tools/lint.pl` | the code rules: DesignKit tokens and parts, the grid, perf, no disk read or wait on the main thread ([ARCHITECTURE.md](ARCHITECTURE.md), Layer rules) | `tools/lint.pl grid` runs one |
| `tools/docs-lint.sh` | the docs, the skills, `hq help` and the hook's start text against the CLI; every path, type, variable, § reference and link a doc names exists | `HQ_APP` or `HQ_RUN`: the test copy whose `hq help` it reads |
| `tools/perf.sh` | a test copy at rest on copies of the user's store and vault | `PERF_SEED=1` on the seed, as `--check` runs; `PERF_ARCHIVE`, `PERF_BUSY=10`, `PERF_STATES=1`, `PERF_SAMPLE=<file>`, `PERF_OPEN=<note title>` (opens, scrolls and closes that note in rounds, its times in `perf open` lines); `--check` holds the seed to its budget table, one line per measure: part of `check.sh --release` |
| `tools/launch.sh` | a launch's memory and timing | |
| `tools/crash.sh` | the newest crash report's stack | |
| `tools/gate-report.sh` | the gate's summary from `/tmp/HQ-check` | |
| `tools/hq-usage.sh --since <date>` | what sessions typed that `hq` refused | |

Each runs beside the user's HQ and in the background. Every tool that starts a test copy stops it when it ends, fails or is interrupted (`tools/watchdog.sh`); `check.sh` warns when one still runs at its end.

## Snapshots

- A pass starts once the launch settled (its tasks drawn, its vault read). A page drawn narrower than its width, or whose setup finds nothing (`need`), fails by name; a resize of the window by anything but the pass prints `SNAPSHOT RESIZED` with its caller.
- `SNAP_ORDER=1` adds 1504 light in order, two halves side by side (the second starting on the first's last page: `APP_SNAPSHOT_SPAN`), and fails a page drawn otherwise after the page before it: a page's setup leaves nothing to the next. `check.sh --release` runs it, and every gate checks each page for what the page before left (`TestReset`; 2026-12-03, Co). After each page, its reset held still fails naming what it still leaves (a fold, the page scrolled, a selection). A capture leaves out an overlay scroll bar, which shows only for a moment after a scroll.
- Look at every snapshot you touched. Glass and toolbar color are judged only on foreground captures.

## Writing a UI check

- Each group starts on the same seed (`scenario`), adds what it needs and passes alone or in any shard. `TestReset.page` resets the page for groups and snapshot pages alike, and a check fails naming what it left.
- A lookup a check needs goes through `require`, which fails by name when it finds nothing: never a silent `if let`.
- `check` waits until its condition holds (one that awaits too); `fail` records a failed fixture at once; `settle()` waits until the windows hold still (before a check that something did *not* happen); a click waits until its anchor shows (a missing one fails). `wait` only for what is measured in time.
- Anchors cost no view of their own under `.uiTestAnchors()`, so every SwiftUI root AppKit hosts (a row, a card, the modal) and every `ScrollView`'s content gets one: an anchor outside any makes a view of its own and the perf checks measure a heavier copy, and one in a scroll view its group spans neither scrolls into view nor clips.
- **A part at a width the window can't take** (the window stops at `Metric.windowMin`, 720 pt): host the part alone in its own `TestWindow` at that width, as `teamRowLadder` does, and read its anchors there.
- Look a row's cell up again after every action. A check's condition looks up what it judges: a value read before the check never changes while it polls.
- A flaky check is fixed at its cause, never retried around. A new or changed check passes five runs in a row under load before it merges (ITERATION.md, Each task).
- **A check on a time** reads one time: it seeds its dates and judges them from one `now`, on a whole minute as the notes keep it, with HQ's own clock held (`TestRun.clockHeld`).
- **A perf check** judges the work: the main thread's instructions (`ThreadWork`, `Stall.work`), which no load beside changes, a median with margin, the clock only a loose bound, and it fails when the work doubles (2026-12-03, T-993).

## Seed data and galleries

`APP_SEED=1` loads the sample data: sessions in every state, tasks with subtasks, tags and projects, descriptions with checkboxes and code, the backlog, PRs in every state, an issue, files, artifacts, closed sessions, reminders, an Archive of eight stories. `APP_SEED=large`: 500 tasks and 30 sessions. `APP_KIT_GALLERY=1` shows the parts gallery, `faces` 120 faces at 16, 22, 40 and 72 pt, `people` the same as people, `animals` every animal, `props` every prop on every animal at 64, 26 and 16 pt, two props a page (`props-1-light.png`…); a face gallery is drawn in each theme (`faces-synthwave-dark.png`).
