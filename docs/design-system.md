# Farscreen design system: an observatory at night

Decided for this run on 13 November 2026 (the owner reviews it later; see `docs/design-review/`). Farscreen draws its
own interface, without Liquid Glass, system materials or SF Symbols, and stays a native Mac app (SwiftUI and AppKit,
real menus, keyboard, VoiceOver, Light and Dark, Increase Contrast, Reduce Motion). Code:
`App/Sources/Design/DesignSystem.swift` (tokens), `Controls.swift` (controls), `Glyphs.swift` (icons).

## The idea

Your computers are windows lit in the dark, seen from far away. The library is a deep blue-black sky; each saved
computer is a window showing its last screenshot (lit) or an empty pane (unlit, with a small glyph for the kind of
computer). A thin horizon line of status runs along the bottom. Lamplight (warm amber) marks the one thing to do
and anything active; the horizon (pale teal) marks focus and status. In Light Mode it's the same scene at dawn: a pale
sky, deeper ink, the same lamplight. The session window gets out of the way: the remote screen is the picture,
letterboxed in near-black, with a slim bar that appears only at the top edge.

## The icon, and where the palette comes from

Original vector art (`Design/icon/make-icon.py` writes the SVGs; `script/render-icon.sh` renders the Icon Composer
file `App/Resources/AppIcon.icon` with light, dark and tinted variants): a glowing screen with a pointer in it, above a
horizon line with its reflection below, under a few stars. Night sky #070C19→#15223F, lamplight #FFD98A→#F0A642,
horizon #7CC4D4, star ink #E9EEF7; at dawn the sky runs #C9D6E8→#F2E3CF and the horizon is #2F6F86. The interface
tokens below are these colours, adjusted for contrast. (A first draft with a cross-barred window was dropped: it read
as another company's logo.)

## Colour roles

| Role | Night (Dark) | Dawn (Light) | Used for |
|---|---|---|---|
| `sky` | #0A1020 | #E6ECF4 | Window background |
| `surface` | #111A2E | #F6F8FB | Cards, sheets, Settings, the session bar |
| `raised` | #19243C | #FFFFFF | Fields, hovered rows, unselected segments |
| `ground` | #070B15 | #D8E0EB | Below the horizon: the status strip |
| `unlit` | #0E1628 | #D5DDE8 | A computer without a screenshot |
| `ink` | #E9EEF7 | #142036 | Text and icons |
| `inkSecondary` | #AAB5C9 | #43516A | Second lines, labels |
| `inkTertiary` | #8794AC | #535F77 | Placeholders, notes |
| `hairline` | #24314D | #C7D1DE | Decorative separators only |
| `controlLine` | #66779A | #717E93 | Outlines of fields and secondary buttons |
| `lamp` | #F2B85B | #E5A03A | Primary button, selected group, switches on, a connected computer's glow |
| `lampEdge` | #F2B85B | #9A5D0C | The edge of everything lamplit (carries the 3:1 at dawn, where the lamp is pale against the sky) |
| `onLamp` | #1A1206 | #1A1206 | Text on lamplight |
| `lampText` | #F5C57A | #8A5208 | Lamplight as text (notices, quiet buttons) |
| `horizon` | #7CC4D4 | #2B6A80 | Focus rings, the horizon line, nearby computers |
| `connected` | #74D39C | #186E41 | Status dot, always with the word "Connected" |
| `danger` | #FF8E7E | #B0281E | Changed identity, destructive buttons, always with words |
| `letterbox` | #05080F | #05080F | Around the remote screen (always night) |
| `scrim` | #03060C at 62% | same | Behind cards over a window |

Increase Contrast has its own values for every role (see `Tone` in DesignSystem.swift). Windows are always opaque, so
Reduce Transparency changes nothing.

### Contrast (WCAG AA), measured

Text needs 4.5:1 and controls, outlines and focus rings 3:1, against every surface they can sit on. Measured with
`python3 script/contrast.py` (exit status 1 if anything fails); all pass:

| Colour (needs) | Mode | sky | surface | raised | ground | unlit |
|---|---|---|---|---|---|---|
| ink (4.5:1) | night | 16.3 | 14.9 | 13.3 | 16.9 | 15.5 |
| ink (4.5:1) | dawn | 13.7 | 15.3 | 16.3 | 12.2 | 11.9 |
| inkSecondary (4.5:1) | night | 9.2 | 8.4 | 7.5 | 9.5 | 8.7 |
| inkSecondary (4.5:1) | dawn | 6.7 | 7.5 | 8.0 | 6.0 | 5.8 |
| inkTertiary (4.5:1) | night | 6.2 | 5.7 | 5.0 | 6.4 | 5.9 |
| inkTertiary (4.5:1) | dawn | 5.4 | 6.0 | 6.4 | 4.8 | 4.7 |
| lampText (4.5:1) | night | 11.9 | 10.9 | 9.7 | 12.3 | 11.3 |
| lampText (4.5:1) | dawn | 5.4 | 6.0 | 6.4 | 4.8 | 4.7 |
| connected (4.5:1) | night | 10.4 | 9.5 | 8.5 | 10.8 | 9.9 |
| connected (4.5:1) | dawn | 5.3 | 5.9 | 6.3 | 4.7 | 4.6 |
| danger (4.5:1) | night | 8.5 | 7.8 | 6.9 | 8.8 | 8.1 |
| danger (4.5:1) | dawn | 5.6 | 6.2 | 6.6 | 5.0 | 4.8 |
| controlLine (3.0:1) | night | 4.2 | 3.9 | 3.4 | 4.4 | 4.0 |
| controlLine (3.0:1) | dawn | 3.5 | 3.9 | 4.1 | 3.1 | 3.0 |
| horizon (3.0:1) | night | 9.7 | 8.8 | 7.9 | 10.0 | 9.2 |
| horizon (3.0:1) | dawn | 5.1 | 5.7 | 6.0 | 4.5 | 4.4 |
| lampEdge (3.0:1) | night | 10.6 | 9.7 | 8.7 | 11.0 | 10.1 |
| lampEdge (3.0:1) | dawn | 4.5 | 5.0 | 5.3 | 4.0 | 3.9 |
| onLamp on lamp (4.5:1) | night | 10.4 | | | | |
| onLamp on lamp (4.5:1) | dawn | 8.3 | | | | |

## Type

Lexend (SIL OFL), bundled as a variable font and drawn at exact weights through the `wght` axis
(`Typeface.nsFont`). Interface text only; addresses are Lexend too; certificate fingerprints use the system monospaced
face because they are data to compare, not interface. Remote screens keep their own fonts.

| Token | Size | Use |
|---|---|---|
| `.title` | 28 | Onboarding titles |
| `.title2` | 22 | Empty library |
| `.title3` | 18 | Card titles |
| `.callout` | 15 | Section heads, larger buttons, card body |
| `.body` | 13 | Everything else |
| `.footnote` | 12 | Second lines, notes, status |
| `.caption` | 11 | Protocol label in unlit windows |

Weights: 400 regular, 500 medium (buttons, labels), 600 semibold (names, titles). Settings › General › Text Size
scales every size by 1.0, 1.15 or 1.3 ("larger text").

## Space, shape, motion

Spacing 2, 4, 8, 12, 16, 24, 32, 48. Radii: 6 key caps, 8 controls, 10 computer windows, 13 group chips, 14 cards.
Controls are 28 pt high (34 for large). The top strip is 40 pt and sits beside the window buttons; the horizon strip
is 30 pt. Computer windows are 16:10, at least 220 pt wide, in as many columns as fit.

Motion is short and quiet: 0.14 s for presses and hovers, 0.24 s snappy springs for overlays and the session bar.
Reduce Motion turns every animation off (the connecting line becomes a still bar).

## Controls

- **Primary button** (`PrimaryButtonStyle`): lamplit, `onLamp` text, `lampEdge` outline. One per surface.
- **Secondary button**: `raised` fill, `controlLine` outline; destructive ones are `danger` text and outline.
- **Icon button**: a glyph in a 28 pt square; hover fills `raised`; "on" is lamplit.
- **Quiet button**: lamplight text only (Not Now, Try Now, Forget).
- **Group chip**: text; the selected one is lamplit with a `lampEdge` outline; computers can be dragged onto a chip.
- **Field** (`FarscreenFieldStyle`): `raised`, `controlLine` outline, a 2 pt horizon outline while focused.
- **Switch** (`FarscreenSwitchStyle`): 36 × 20; off is an outlined track with a grey knob, on is lamplit with a dark
  knob. Keeps the toggle role and On/Off value for VoiceOver.
- **Segmented choice**: two to four options in an outlined track; the selected one is lamplit and semibold.
- **Choice menu**: a field-shaped button that opens a standard menu (the menu itself is macOS's).
- **Card overlay** (`cardOverlay`): Farscreen's sheet, a `surface` card over the dimmed window; Escape and a click
  outside close it; Return is the default button.

## Icons

`Glyphs.swift`: 34 glyphs on a 16 pt grid with a 1.5 pt round stroke (plus, search, close, chevrons, check, gear,
edit, trash, more, info, display, displays, keyboard, clipboard, pointer, speaker, eye, full screen, exit full screen,
fit, actual size, resize remote, power, refresh, lock, shield, warning, nearby, group, laptop, tower, terminal,
question). Kinds of computer use generic shapes (a laptop, a tower, a terminal), never company logos.

## Screens

- **Library**: the top strip (groups, search, Add Computer), the computers as windows, "On this network" with dashed
  unlit windows for computers found nearby, and the horizon strip ("6 computers · 1 connected", Offline, Looking on
  this network). Empty: an unlit window over the horizon, with Add Computer and Look on This Network. Notices (a
  damaged or newer library file, Keychain trouble, membership) appear as one quiet line under the strip.
- **Computer card**: address first (it fills the name), name, VNC or Remote Desktop, the kind of computer, user name,
  password (Keychain), domain (RDP), group, and "Display, keyboard and sharing" options.
- **Session window**: the remote screen edge to edge; the bar (name, status word, scaling, displays, keys, full
  screen, disconnect) appears when the pointer reaches the top edge. Overlays: connecting (a quiet line of
  progress), signing in, reconnecting (a pill over the dimmed last picture, never an error box), first identity,
  changed identity (the warning; "Don't Connect" is the default), ended.
- **Settings**: General (default scaling, pinch to zoom, looking on the network, text size, the welcome window) and
  Privacy & Security (screenshots on or off and Clear, accepted server identities with Forget, a note on passwords).
- **Onboarding**: MaclovingOnboarding in this look (Lexend, the palette, Farscreen's buttons): welcome with a small
  live piece of the library, what to turn on over there, finding computers nearby (with live status), done.

## What stays the system's

The menu bar and menus, context menus, the shared Macloving About window, alerts, the window buttons, scroll bars,
and the local network permission prompt.

## Decisions

- 13 Nov 2026: night/dawn observatory look, Lexend, lamplight and horizon as the two accents (this session; the
  owner reviews later).
- 13 Nov 2026: `lampEdge` added so every lamplit control passes 3:1 at dawn without darkening the lamp itself.
- 13 Nov 2026: session chrome always night, whatever the system appearance, so the remote picture isn't framed by a
  bright window in Light Mode.
