# 12. Look

### Color

HQ has its own palette, **Slate** (2026-12-03, T-1005, Co picked it among Stock, three tuned families and three of its own, in the mockup [HQ Colors]): cool blue-gray neutrals, even roles worked in OKLCH, a violet for merged. **One hue, one meaning**: the Mac's accent for selection, links, a window's main button and work in motion; gray for a control that is on (as macOS draws the accent in a background window); a role each for what waits on the user, what finished, what broke, marked text and merged; label hues that mean nothing, for names; neutrals for the rest. Every value has light, dark and Increase Contrast variants (`Palette`), and the accent the user chose stays theirs.

Every color token is one `Ink.Paint` per meaning: SwiftUI takes it as a style (`.color` where a `Color` is asked), AppKit its `.ns`; a role's mark, fill, text, wash and edge are Paints too (2026-12-04, T-1077: the `…NS` twins and the `needsYou`, `failed`, `done`, `doing` and `blocked` aliases went).

| Token | Is | Light / dark |
|---|---|---|
| `content` (canvas) | the page and the modal under the cards | #EFF4FC / #0A0C11 |
| `card` (surface) | every raised card, and the task list's trays (T-1147) | white / #16181E |
| `cardHairline` | a card's edge | 7% black / an 8% white highlight (stronger with Increase Contrast) |
| `rowRule` | the line between rows in a card | 6% |
| `shadowNear`, `shadowFar`, `shadowLifted` | a card's contact shadow (1 pt), its soft far shadow (12 pt, 4 down), and the far one under the pointer (20 pt, 8 down) | black, deeper in dark mode |
| `neutralFill` | a project's or a tag's capsule, a blocked-by chip, the problem banner, a box in the modal | the quaternary fill |
| `quietFill` | a diagram's boxes, every other row of an expanded table: a step under the card they're on | 3.5% black / 3.5% white |
| `hover` | hover on a custom row or card (a control takes `.hoverPlate`) | the quaternary fill |

**The roles** (`Ink.Role`): each is a mark, and from it by **one recipe** (`Recipe`) a wash (8%: a callout's box, a card lit by its state), a fill (14% over the card in light, 20% in dark, 18% and 26% with Increase Contrast: capsules, pills), an edge (35%: a callout's border, a glowing card's edge; 2026-12-04, T-1077: cards took the recipe's wash and edge, their edge from 55%) and text in the mark's own OKLCH hue and chroma, its lightness moved until it reads on its fill: 4.5:1, 7:1 with Increase Contrast. Selection keeps the accent's 20% row and its ring.

| Role | Means, and only that | Light / dark mark | Where |
|---|---|---|---|
| accent | selection, links, a window's main button | the Mac's accent | selected rows and cards, links, a modal's prominent button, the unread dot, the note callout |
| `on` | a control that is on | #6E7480 / #5E636E, white text; `onFill` a soft gray for a small toggle, primary glyph | section toggles (Done, Pending, Pinned Only), the Projects button while some are hidden, a story's and a card's description and filter toggles, an open team, a pinned file or artifact (its pin in primary) |
| `motion` | work in motion | the accent; blue when it is graphite | working and compacting, a doing task, running checks, a working capsule and card light, the progress bar's doing |
| `attention` | waits on the user | #F68600 / #FF9C3F | asks, plan, ping, who waits, wait counts, a PR waiting for their review, a due reminder |
| `success` | finished well | #2EAF6B / #52CD86 | done, checks passed, approved, all clear, the tip callout |
| `danger` | broke | #E2484F / #FA686A | a failed session, checks failed, changes requested, errors; blocked in its **mark** alone (the ⊖ before a reason or on a blocked-by chip, the Blocked glyph), its words and chips quiet |
| `marker` | found or marked text | #F9D544 / #F6D653 | find (a match at 40% underlined a deeper yellow, the one shown solid behind black text), `==highlight==` at 20%, the warning callout |
| `merged` | a merged PR | #7C63D6 / #9E8CF4 | its tile, glyph and word |
| neutral | everything else | `.secondary`, the quiet tile | open, draft and closed PRs and issues, files, artifacts, idle, ended, todo, backlog; `.tertiary` only for decoration (under 3:1) |

**Label hues** (`LabelColor`): blue, indigo, purple, pink, brown, mint, teal, cyan and gray, at one lightness and chroma, for tags, projects and roles, the question callout (indigo) and the sky. They mean nothing: a name's color, the one it gives or the one the user picks with a right-click in the modal. Red, orange, yellow and green are no longer label hues; a name that had one reads and is stored again as the nearest (red as pink, orange and yellow as brown, green as mint; once at launch, `migrateLabelColors`), and a role note's `color:` the same at read. Chips are **neutral capsules** (`neutralFill`, secondary text, regular weight, a symbol in a 12 pt slot: SwiftUI's chips as the task list's, 2026-12-04, T-1077, Co) with the color only in their mark: a 6 pt dot for a tag, the tinted `package` for a project. Color never carries meaning alone: every glyph has a shape.

**The sky**: a 3 × 3 mesh gradient behind the top 420 pt of the page, fading into the canvas, under the toolbar and the section bar so their glass refracts it. Its three colors follow the day: **calm** (the accent, indigo, teal) when nothing needs the user, **needs you** (attention, pink, coral: the warm sky, no violet since T-1005) while anything does. At its top it's 24% strong in light mode, 30% in dark; it crossfades over 1.4 s when the mood changes and never moves otherwise. The modal has its own sky at 70%: warm for a session that waits, calm otherwise.

**Look** (2026-11-24, T-642, Co: tried step by step, each light behind a switch in Settings › Appearance with its strength, 25% to 200% of the look as first designed, in steps of 5%, its value beside it; the defaults are his picks). **Sky**: None, Top (the sky above) or **Top and Bottom** (the default: it also glows at the window's foot, 360 pt, its colors the other way round and fainter, 60% of the top's at the corners), in the page, the modal and behind a pinned header; one strength for both, 80% by default. The sky redraws as its mood, strength or the accent changes (`SkyLayerView` redraws on `needsDisplay`; until 2026-11-24 it never did, and the page kept its first mood, T-790). **Light when it needs you** (on, 50%): a card that glows (needs the user, failed: a session card or team, a session's needs-you box, a PR's review box) lights up from its leading side, its color at 22% of the strength fading to nothing at 80% of its width, in place of the recipe's flat 8% wash, and its glow is 1.4 times stronger, wider and falls 4 pt below it. **Light while it works** (on, 130%): a session card whose session or any of its team works takes work in motion's color the same way, without a glow. **Lit cards** (on, 40%): every raised card (SwiftUI's `surface()` and the task list's `CardsView`) catches the light: a 1 pt rim just inside its top edge (`Ink.rim`, fading out by 30% of its height), a faint fall of light down its fill (`Ink.fallTop`, `Ink.fallBottom`), and a wider, lower far shadow tinted violet in light mode (`Ink.shadowLit`, 22 pt, 8 down). **Frosted cards** (off, kept to try): raised cards keep 72% of their color at 100% (44% at 200%), so the sky shows through them; their shadows are cut out under them, the contact shadow goes (from SwiftUI's cards too since 2026-12-04, T-1077), and so do a block's tray's, a card too (T-1147); the hover bars that float over rows stay solid (`surface(solid:)`). No blur: only the sky's gradient is ever behind a card, so see-through looks the same and costs nothing while scrolling. Frosted off, nothing shows the sky through it: a done task's flat card sits on the page's own color (in `CardsView`, its far shadow's layer is filled with it), so it looks the same at the top and foot of the window as in the middle (2026-12-04, T-1085, Co: they caught the sky's light), and so does every tray (T-1125, T-1147). **Richer marks** (off, a switch alone): section and kind tiles with a gloss along their top edge and a soft shadow of their color (`tileFill`), progress bars lit from above (`markFill`, `NSColor.markTop`), a session card's face raised on a soft shadow. Increase Contrast keeps cards solid and unlit. `Look` holds them and posts `Look.changed` for the AppKit views.

### Type

macOS text styles. Body 13 for titles and rows; Subheadline 11 for second lines, chips and meta (monospaced digits); keys in Subheadline mono (repo and branch lines are Subheadline, not mono); section headers Title 2 bold; the modal's title Title 1.

### Space and shape

`Space` on the 4 pt grid (`xs 4 · sm 8 · md 12 · lg 16 · xl 20 · xxl 24 · section 32`). Radii: chips 6 (label chips and state pills are capsules), controls 8, rows 8, cards 16, section tiles 7, Quick Open 26; glass controls are capsules; nested corners are concentric (rows sit 8 pt inside a card). No size nudges a step off the scale (2026-12-04, T-1072, Co): rows 8 pt in a card and their radius 8, header and modal buttons and the search field 8 pt from their sides, an icon 4 pt from its text; a chip's or count's text stays 6 pt from its ends (`Metric.pillPadding`, a size of its own: 8 cost full cards their chips; 2026-12-04, Co); `tools/lint.pl grid` refuses a `Space` step plus or minus anything but a multiple of 4.

- A row keeps no empty slot for a part it may not have (a face, a key, a dot): the next part moves in, or the slot shows its placeholder (the dashed square) as everywhere else.
- Fixed columns are as wide as their longest real value; the middle grows and truncates with an ellipsis, the edges stay put.
- A control keeps its size in every state (Copy Link as wide with its checkmark as with `link`).
- Glyphs sit centered in their slot at any zoom; controls in a corner sit as far from both edges as the window's own (§8).
- **View › Zoom** (85% to 150%) scales every size: text, rows, faces, spacing, the page's column, the sky, the section bar, the modal and Quick Open. Each step lays them out at once, as a launch at that zoom would (2026-11-11, T-432). The native toolbar and the menus keep their size. The column centers in the width the scroll view leaves it: with scroll bars shown always, without the bar (2026-11-13, T-436).

### Icons

**Every icon is Phosphor's, bold** (2026-12-01, T-869, Co: one bold family; https://phosphoricons.com, MIT), its **fill** weight for discs and on states (done, failed, checks, all reviewed; flag, pin and a story's filter while on; a role chip; the no-session avatar). Named once in `KitIcon` by their Phosphor names; `Vendor/phosphor` holds the SVGs and `tools/vendor-phosphor.sh` compiles them into the app (`PhosphorIcons`), so no file is read to draw one; the self-test checks each case has its SVG. A view asks for an icon at a box size (`Metric.icon…`): a glyph spans 208/256 of its box and its bold stroke is 24/256, so the box sets both, about 1.2 times the SF point size it replaced:

| Box | Where |
|---|---|
| 11.5 pt | a pinned header's 18 pt tile |
| 13 pt | a card's marks (reminder, description, filter, chevron), pill icons, kind tiles (20 pt) |
| 14 pt | link chips and checks, centered over their 12 pt slot; the section bar; small buttons in rows |
| 15 pt | section tiles (24 pt) |
| 16 pt | header and modal buttons (a 1.5 pt stroke, the status glyphs') |
| 18 pt | the native toolbar, Settings' tabs (they don't zoom) |
| 20 pt, 36 pt | beside a large field (Quick Open, Setup); an empty state |

The PR glyph is Phosphor's `git-pull-request` (the drawn one of T-868 went), a PR's review on its chip a seal (`seal-question`, `seal-check-fill`, `seal-warning-fill`, T-945: apart from the checks' discs), merged `git-merge`, closed `x-circle`, an issue `record`. Roles are one mask (`mask-happy`): Phosphor has no theater masks. Slack links show Slack's mark (`slack-logo`). HQ's menu bar mark and faces are its own art; what macOS draws (the search field's magnifier, window buttons) stays Apple's.

### Status glyphs

Phosphor icons drawn at a box (`Metric.glyphBox`) that makes their ring 14 pt in a 16 pt slot, with a 1.56 pt stroke (2026-12-01, T-869). Marks inside discs are cut out. Plan and ping are drawn discs, as Phosphor has none; the unread dot stays a dot. A glyph that is a button takes a click anywhere in its slot, the middle of a ring too (2026-11-16, T-487).

| Task | Glyph |
|---|---|
| backlog | secondary `circle-dashed` |
| todo | secondary `circle` |
| doing | motion (the accent; blue under graphite) `circle-half` (fill), its left half filled |
| done | green `check-circle` (fill) |
| Blocked, blocked by a task (AppKit rows) | red `minus-circle`, fill and bold |

| Session | Glyph |
|---|---|
| permission, question | orange `warning-circle` and `question` (fill) |
| plan, ping | orange drawn disc with three lines, with a bell |
| failed | red `x-circle` (fill) |
| done, unread | accent dot |
| working | motion `circle-notch`, turning as running checks do (2026-12-02, T-978, Co: as GitHub Actions; Core Animation, no redraw) |
| compacting | motion `circle-dashed` |
| idle | secondary `circle` |
| ended | tertiary `circle-dashed` |

### Glass, materials, motion

**Liquid Glass is the layer that floats**, never the content: the toolbar (system glass), the section bar, each section header's control group, the modal's header buttons, sheets (system) and the Quick Open panel. Neighboring glass shares a `GlassEffectContainer`; custom glass is interactive (it answers the pointer on macOS 27). Cards, rows and the page get none: they are raised surfaces (see-through with Frosted cards, §12 Look, never glass) (`.surface()` in SwiftUI, `CardsView` in AppKit) on the canvas, with the sky behind.

**Motion** goes through `Motion` (`Motion.appKit` for AppKit rows and cards), each one saying something: a card **lifts** under the pointer (0.18 s); the section bar's highlight **glides** to the section in view (0.32 s); a task's status glyph **pops** when the user changes it (a 0.34 s spring around its center); counts and times **roll** (`numericText`); the sky **crossfades** with the day's mood (1.4 s). HQ ignores Reduce Motion: its own animations are short and say something. A change of many rows at once (a search keystroke) happens in place, without fades. **Every change lands at once; the motion is drawn on top** (2026-12-04, T-954, Co): the outline's rows, cards and trays take their new places in the change itself, with no AppKit animation, and `RowMotion` draws each moved row sliding from where it was (0.25 s, ease in and out), new rows fading in and rows that go fading out as an image of themselves (0.18 s); the cards and trays slide with them (`CardsView`). The motion is additive Core Animation over frames already final: it never holds a change, a click or a drop always meets the rows where they are, and a change mid-slide goes on from where the rows show. A move by keys and a drop land without motion: the next press finds the row there (2026-11-16, T-514, kept). A window not on screen (a locked screen, covered by others) takes no motion. After each change the next layout checks every row is on its place; one that isn't is a defect, logged and put back. This replaced rows that held each change until AppKit's slide landed, then were watched and repaired (T-503, T-534, T-954). A row view AppKit no longer tracks goes at the next layout once no change or drag holds it: a row moved half off the window's edge, its height changing in the same update, left its old view below the outline (2026-12-02, T-960). Nothing loops but a working session's face (§10), the glow of a card or a face in who waits breathing for the user (§11), and a ring that turns while something runs: a PR's running checks, Refresh while HQ asks GitHub, Reload while a page loads (2026-12-01, T-870: `SpinningIcon`, a layer turning clockwise, a turn in 1.6 s; still in test copies, `Motion.still`). What moves on its own runs on Core Animation, on the render server: the face's head parts are layers with a keyframe sway (`FaceLayer`), the glow's peak fades over the held glow (`BreathingView`), the sky's moods crossfade (`SkyLayerView`). Never a `TimelineView`, a display link or a SwiftUI animation that redraws every frame, and nothing drawn through SwiftUI's GPU renderer (`Canvas`, `MeshGradient`, `ImageRenderer.cgImage`): it holds about 250 MB for seconds after each use (`tools/lint.pl perf` flags them; `// perf: ok <why>` for a drawing made once on the CPU, or a debug aid).

### Pointer

**As macOS does** (2026-11-18, T-601, Co): buttons, toggles, pop-ups, menus, icons, faces, chips, checkboxes, rows and cards keep the arrow; the pointing hand shows only over a link in text: a note's or a notification's rendered links (`LinkText`, a tracking area that follows scrolling, the arrow between links) and a table cell's (`MarkdownCell`). Text keeps the I-beam. A card's fold chevron is its own button, not AppKit's disclosure (2026-11-10). A card has no grip: it drags from anywhere, as a Finder icon does (2026-11-10). No cursor rects: they go stale as the page scrolls. `tools/lint.pl code` refuses the pointing hand outside the text-link code, and cursor rects.

### Hover

**A plate under the pointer on every small control** (2026-11-20, T-637, Co: option A of the v18 mockups), as macOS 26 draws borderless toolbar buttons and Finder's path bar: faces, status glyphs, keys, the project chip, blocking tasks' chips, link icons, reminder marks, chevrons and card toggles, a session's state capsule on its card or an open team's row (T-996), section header and modal buttons, a section's fold title, the section bar, who waits, the team toggle, Show N More, and in the center the faces, names, chips, Focus and the hover bar's buttons. The plate is the rows' quiet fill a step stronger (`Ink.plate`, so it reads on a hovered row), in the control's own shape (a capsule for chips and buttons, a circle around a glyph, a rounded square around a face, concentric with it), a few points outside it so nothing moves, deeper while pressed (`Ink.platePressed`); it fades in and out with `Motion.hover`. On a control that fills itself (Focus) it tints it from above. One part, `HoverPlate`: `.hoverPlate()` and `PlateButtonStyle` in SwiftUI (drawn by SwiftUI over a tracker: an AppKit view inside glass draws black), `HoverPlateView` in the outline's cells, one per cell with a spot per control. What holds a control keeps its own hover: rows fill, session cards lift; a task card stays the same, its own fill under the pointer gone (2026-11-20, Co: only the control under the pointer lights up, §7). Tags, plain text and the native toolbar (bell, New, search) take no plate: tags and text take no click, the toolbar has the system's. `tools/lint.pl code` refuses a hover fill made by hand on a control and the plate's colors outside the part; the UI test's `hoverPlates` group points at each kind and reads its plate.

**Tooltips while HQ is behind** (2026-12-03, T-1030: Co pointed at a failed PR's checks from Ghostty and saw nothing): the user points at HQ without clicking it, so every HQ window shows its tooltips while another app is in front, as plates already do: the main window, its sheets and Settings, set where each window is set up (`.hqWindow()`, every window setting in one place; Quick Open's panel calls `HQWindow.apply`); popovers and Quick Open close when HQ goes behind. A test copy in the background shows none, lets clicks through from the moment each window shows, and drops AppKit's lists and suggestions behind the user's windows: it never draws over their apps (2026-12-04, T-1109). The UI test's `tipsWhileBehind` group reads it on the page and in a PR's window, and every run checks each HQ window it showed has the settings (2026-12-04, T-1077).
