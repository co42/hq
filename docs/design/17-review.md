# 17. Review

A UI step is done when every item holds, light and dark, at 1504 and 756 pt. The snapshots draw 756 pt in light only: dark has no layout of its own (2026-12-03, Co; `SNAP_756_DARK=1` draws it).

1. **Snapshots**: `tools/snap.sh`; look at every image. `tools/lint.pl grid` and the layout probes pass. Glass and toolbar color are judged only on foreground captures (`HQ_FOREGROUND=1`, while the user is away).
2. **bama rules**: `mac-design/design-rules.md` (all 80) and `ux-design`.
3. **HIG**: outline views, lists and tables, sheets, toolbars, drag and drop, color, typography, keyboards, accessibility, searching.
4. **The earlier review** (the macOS 26 UI review of 2026-11-04): none of its flaws return, notably toolbar spacing, empty states that fill their space, status text contrast, truncation, Quick Open's Return, hover states, Settings listing only what works, sheet focus, the Dock menu.
5. **Squint test**: orange is the most visible thing on the page; nothing blue competes. Nothing moves on its own except what §5 and §7 allow.
6. **Keyboard and menus**: every action has a menu bar command and its shortcut; every item has a context menu; tooltips name the action and end with the shortcut; no shortcut collides with a standard one.
7. **Accessibility**: full keyboard reach, Increase Contrast, Reduce Transparency. No VoiceOver code: its two users don't use it (2026-12-04, Co). Reduce Motion doesn't apply (§12).
8. **Truncation**: the longest seed names truncate cleanly (middle for paths), with tooltips; nothing goes to the overflow menu at 756 pt.
9. **Drag and drop**: every drop target shows where the item lands before release; the animation is smooth; a cancelled drag leaves nothing behind; every drop has Undo.
10. **Performance**: with `APP_SEED=large`, typing, expanding, dragging and scrolling never hitch; outline updates are diffs, never a full reload under the pointer. At rest, faces swaying, cards and who waits breathing, HQ uses no CPU and no GPU memory to speak of (`tools/perf.sh`; the UI test's `idle` group), and its launch has no memory peak (`tools/launch.sh`).
11. **Siblings** (§1.9): the screen beside its nearest siblings shows the same left side, selection shape, gestures (§18), empty state and pickers.
12. **Every state**: each item, in each of its states, has its actions and its whole text somewhere (selected, tooltip, modal); nothing is dimmed and inert.
13. **Edges**: rows with their optional parts missing and their longest values, empty sections, the longest status; no slot kept for a missing part; a control keeps its size in every state (§12).
14. **The user's setup**: a view zoom of about 1.15 (glyphs stay centered), about 1200 pt of content, Reduce Motion on (motion still runs, §12).
15. **Real clicks**: a release has one front UI run with no check skipped (ITERATION.md).
16. **Nothing returns from [§19](../DESIGN-HISTORY.md)** without the user asking for it.

Its decisions, dated: [DESIGN-HISTORY.md, §17](../DESIGN-HISTORY.md).
