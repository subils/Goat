# herdrm — HerdrM

Native macOS console for [herdr](https://herdr.dev) (the terminal workspace manager for
coding agents). Sidebar lists Spaces (herdr workspaces) and Agents; the bar at its foot
shows every machine (this Mac + remote herdr hosts over SSH), all at once; the right pane is a pure
embedded terminal running `herdr agent attach` — no chat composer.

## Goat, a fork of HerdrM

**Goat** is a modified HerdrM 0.7.4 (tag `v0.7.4` is the untouched upstream source):
`/Applications/Goat.app`, id `com.gsubils.goat`, version 1.0.0. The licence is PolyForm
Noncommercial: keep `LICENSE.md` as it is, and the credit to HerdrM (missuo/herdrm) and
Herdr in the README and in About. Public at
github.com/subils/Goat, a GitHub fork: `main` goes there with a plain `git push`, and
`upstream` is missuo/herdrm. Actions are off there, and there are no releases or tags.

### User's standing orders

- **Quality bar** (17/12/2026), in the user's words: "quiero que tengas este criterio
  cuando construyas la app: el nivel de detalle así en todo, que todo vaya realmente bien,
  con microanimaciones, sin saltos, sin bugs, todo cuidado, optimizado, y lo que
  necesitamos". Every interaction is checked frame by frame before it ships, cards always
  fill their region (no gaps), and everything the user sees can be moved by dragging where
  it makes sense.
- **No context menus** ("reducirlos a 0"): every action has a way without one.
- **Simplify** ("todo esto iría fuera, cueste lo que cueste, simplificar al máximo"):
  what isn't needed goes.

- Only what is seen is called Goat. Code, module, `Packages`, the Application Support
  folder (`HerdrM`) and the Keychain items (`sb.moe.herdrm.*`) keep their names: upstream
  still merges, and devices and passwords need no copying.
- No settings import (17/12/2026): the one-time copy of HerdrM's settings
  (`LegacyDefaults`, from `sb.moe.herdrm` and the older `dev.bybee.herdrm`) is gone; it had
  already run on the user's Mac. Goat reads only its own domain, `com.gsubils.goat`.
- There is no updater: Sparkle, its feed and menu item are out, since upstream's update
  would install HerdrM over this app. Keep them out when merging.
- The icon is **Lyre** (user's choice, 17/12/2026, after two rounds of proposals): an Alpine
  ibex's horns seen head-on, one polished chrome object on obsidian, light from above and a soft
  reflection on the floor. Brand colours: obsidian (#2A2B31 to #060607) and chrome.
  `Sources/HerdrM/AppIcon.icon` is layered: the obsidian gradient as its fill, the horns as one
  glass layer with specular light (`horns.svg`, a chrome gradient) and the floor glow under them
  (`floor.svg`, no glass). The flat master is `Resources/AppIcon/Lyre.svg` and `docs/icon.png` its
  512 px render; flat PNGs at 16, 32 and 64 px use their own drawing (thicker horns, wider gap, no
  reflection). Don't redesign it. Turned down, don't bring back: the white goat in profile on blue
  (too close to Herdr's ram), goat faces or eyes, horns cut into segments, a ram's spiral, cream
  and black, a prompt as an eye.
- **README pictures** (`docs/hero.png`, `docs/agents.png`, `docs/cards.png`, each with a `-dark`
  twin served through `<picture>`) are Goat live with real Claude Code (haiku) on neutral demo
  projects, shot off screen against an isolated herdr server, never the user's: the window floats
  on Apple's Sonoma Horizon wallpaper (user's choice, 17/12/2026; the same photo in light and dark,
  light first), the window alone (no icon beside it), and its material is real: Core Animation renders
  the window with Apple's own material filters over the wallpaper (`CARenderer`, in the shot's process).
  The demo Claude sessions run as the user's do inside Goat (goat-panel mod, `HERDR_ENV=1`, panel on,
  auto mode), so the terminal has no checklist or agent rows, and the Tasks card is mid-work (one done,
  one in progress). Made-up usage in the Usage card; Claude's footer never shows the account's real use.
  Redo them with the kit in `~/Documents/Goat-publish/live` (`README.md` there); never retouch
  them by hand or use made-up terminal text.
- **The look is Aster's** (user's decision, 17/12/2026; it replaces Herdr's measures): the
  Aster browser, measured on a screenshot at 0.74 px a point. Every size is in `enum Aster`
  (`AsterChrome.swift`) at 100 %, so the default 130 % is Aster scaled up (a 338 pt sidebar,
  52 pt between rows). Keep new chrome on those values; don't bring Herdr's back.
  - The window's background is one system material for the whole window
    (`WindowMaterial`: `.hudWindow`, behind-window, always `.active`) under an even veil,
    white 62 % light and black 50 % dark. No tint of our own: the desktop shows through
    the sidebar as in Aster. HUD was the closest of the system materials to the reference
    (rendered off screen with `CARenderer` over the same wallpaper). The sidebar draws no
    material of its own over it, and there are no hairlines in it.
  - The terminal sits in a card (`contentCard()`), inset 8 pt from the window's top,
    trailing and bottom edges, radius 10, in the terminal's own background: #F7F7F7 light,
    #1E1E1E dark (`Theme.contentBackground`, `TerminalTheme.light/darkBackgroundHex`).
  - Sidebar: a search bar at the top (`SidebarSearchBar`, where the tiles began, 28 pt, the
    tiles' fill, radius and press, its glass in the rows' icon column, "Search" and a quiet
    ⌘K at the end; lit while the palette is open). A click opens ⌘K, as the shortcut does.
    Under it, `Aster.tileGap` apart, two tiles for two pinned agents (`PinnedAgents.swift`). An agent
    row dragged onto a tile pins it there (`PaneDrag`, an app-only UTType declared in
    `project.yml`, so terminals and other apps take nothing), a tile dragged onto the other
    swaps them, a tile dropped anywhere else in the window unpins it
    (`unpinsDroppedTiles()` on the root). Pinning and unpinning are drags only: the rows
    and tiles have no context menu. An agent row shows a small ✕ at its end on hover
    (`TabCloseButton`, over the state mark, hidden while renaming) to close it; a
    double-click renames it. A third pin replaces the oldest, a closed agent frees its tile. Then Spaces and Agents as Aster's rows (`asterRow`: a 31 pt light
    pill for the selected row, 40 pt from row to row, a 16 pt icon box), section titles in
    small grey. At its foot, Settings at the left, a button per machine in the middle (a dot in
    its state's colour when a server isn't connected; a click opens a small card with its
    name, address and state, and for a server Reconnect, Edit… and Remove: no context
    menu) and + to add a machine. Every machine's spaces and agents are always listed.
  - The sidebar button, then Back and Forward (RootView's overlay, one `HStack` of
    `TitlebarIconButton`s `TitlebarMetrics.buttonGap` apart), beside the traffic lights on
    their line while the sidebar shows, as Arc and Dia have them. Hidden with ⌘B, the three
    drop onto the tabs' line and lead the tab bar (`TitlebarMetrics.buttonShown` /
    `buttonHidden`, the sidebar button's centre), and the bar's leading inset
    (`TitlebarMetrics.leading`, past Forward: `buttonsSpan`) keeps the tabs clear of them;
    they move on `move`, started with the sidebar's slide, so all land together (checked
    frame by frame, interrupted too, light and dark, narrow, 80 / 130 / 180 %). Before
    17/12/2026 the sidebar button stayed on the lights' line over the corner of the first
    tab. Its x is Aster's 98.6 pt, or past the zoom button (`WindowChrome.lightsTrailing`,
    measured by `TrafficLightAligner`) at small sizes, where the lights don't scale; in full
    screen it sits at the card's edge.
  - **Back and Forward** (user, 17/12/2026: "dos botons a dalt a l'esquerra, com fan les
    apps amb sidebar com Dia o Arc: un botó per anar endarrere i un per anar endavant").
    `Navigation.swift`; the rules in HerdrKit `NavigationHistory` (`NavigationHistoryTests`).
    A place is the pane on screen (it names its space and tab) or a standalone terminal
    (`NavigationPlace`), noted a turn after the selection changes (`noteNavigationSoon`), so
    the steps inside one action (a space, then its pane) aren't places. A visit after Back
    drops what was ahead; a place left within a second of being visited is replaced by the
    next (⌥⌘] cycling and ⌘K jumps leave only where they stop), but never one reached with
    Back or Forward. Back and Forward skip places that are gone; a snapshot drops closed
    panes from the history for good (`forgetNavigation`), a moved pane keeps its place
    under its new id (`renameNavigation`, from `beginPaneMoves`). They switch through the
    click paths (`selectAgent`, `selectShell`), so switching looks exactly like a click.
    Kept in `AppModel.navigation` for the run only, 100 places at most; the app has one
    window, so it is the window's history. With nowhere to go a button is disabled: its
    glyph at 40 % (faded with `quick`) and no hover or press wash (`AsterIconButtonStyle`
    shows none for a disabled button). Go › Back ⌘[ and Forward ⌘], disabled likewise
    (`NavigationAvailability`, a focused value, as `tabLayoutActive`). Filmed off screen with
    real clicks posted to the window: `~/Documents/Goat-publish/films/nav-history-2026-12-17`
    (`kit/README.md` there).
  - Floating cards (`floatingCard()`, tokens `Theme.floatingCard`, `cardEdge`,
    `cardShadow`, `cardRadius`, `cardShadowRadius/Y`, `cardGap`): the terminal's card, each
    pane of a split and any panel over the material (the inspector too) use them, so they
    match. When panes share the card area (a split tab on screen: `PaneArrangement`, in
    `PaneCards.swift`) the outer card fades and each pane is its own card, `cardGap` apart
    (the card's margin to the window's edge, and the right panel's gap), the bar then on
    the material, the same gap under it (`PaneArrangement.topInset`). Nothing is drawn
    behind the panes: the gaps and the outer corners show the window's material, the
    "liquid glass" (user, 17/12/2026: "els borders no són rodons i no ha de ser sòlid negre
    a tot"; until then the area behind them was painted in the terminal's colour, so a
    split was one dark block with square bottom corners and a thin line between panes).
    The terminal area's own backgrounds (`DetailView.areaBackground`) are there only for a
    pane alone, rounded at the bottom like the card and fading with it. No line between
    panes: the gap is the handle, a little wider than the gap, with the resize cursor and
    the right panel's grabber on hover (`InspectorHandle`, shared); the pane without the
    keyboard is veiled. `floatingCard(shown:)` keeps the structure, so terminals keep
    their sessions as panes split and join.
  - Splitting and joining spring with `move` (user: "no és smooth"; `PaneCardMotion`,
    `DetailView.arrangementChanged`). Only a change of panes within the tab on screen moves
    (⌘D, a subagent opened from the Agents card, a pane closed, herdr's zoom); another
    tab, a divider drag or the window resizing shows at once. The cards that stay slide and
    resize to make room; a new card grows out of the edge on the far side of its slot from
    the pane it was split from (`PaneArrangement.edge`), so its edge and its sibling's move
    together, a gap apart, and cards never overlap; a closed pane's card shrinks into that
    edge and fades as the neighbour takes the room, as an empty card. New and closing cards fade with the same spring. Each card
    is drawn twice: with its terminal, and under it, by pane id, hidden while the
    terminal is there (`tabLayoutArea`), so a card whose terminal goes mid-motion keeps
    moving from where it was instead of vanishing. Folding into one pane, the panes
    stay cards until the motion has settled (`paneCardsShown`); only then does the card
    around a pane alone, and the colour behind it, fade in with `quick`, so neither
    covers the fold.
    Terminals are held at the smaller of their size before and after, taken at once, and
    get their final size once the cards have settled (`InspectorTiling.settle`), as the
    right panel's cards: each terminal resizes once per change (at the start when it
    shrinks, at the end when it grows) and never on a frame of the motion, never spilling
    out of its card; a new pane's terminal starts at its final size. The header is laid
    out at least as wide as the held terminal, so a card growing in brings it whole. The
    model's arrangement is pruned to the panes the last snapshot still has (a closed pane
    leaves herdr's tree a moment before the new tree arrives: `LayoutNode.keeping`), and
    a pane Goat closes itself (`AppModel.closePane`: the header's ✕, a subagent's row)
    folds from the click (`closingPanes`), before herdr answers. A closing card is empty
    from the start of its fold (its terminal hidden at once), so the line herdr's attach
    prints as it ends ("terminal attach ended…") never shows. A
    change the view hasn't taken in yet still draws the arrangement it starts from, so a
    motion never begins with a frame of where it ends. The motion starts a turn after the
    hold, from a frame that drew the new pane at its edge. With Reduce Motion everything
    lands at once. Filmed off screen, frame by frame, against an isolated herdr server:
    the kit and the films are in `~/Documents/Goat-publish/films/split-cards-2026-12-17`
    (`kit/README.md` there; slow motion with `GOAT_SLOWMO`, real-speed checks of
    main-thread gaps and terminal sizes with `GOAT_PROBE`).
  - Hover and press (`AsterRowButtonStyle`, `AsterIconButtonStyle`, `asterRow(pressed:)`,
    tiles): hover shows at once and fades out with `quick`; pressing adds a deeper wash
    (`Theme.rowPress`, `controlHover`, `controlOn`, `controlPress`) at once and lets go with
    `quick`. Rows on `RowMouseHost` get the press from `onPress`. No scaling on press.
  - Contrast: text keeps 4.5:1 against the material at its lightest (measured: #E1E9EF
    light, #2B3C48 dark), the selected pill, the cards, the bar and the palette;
    `ContrastTests` checks every text token. Status colours are vivid for icons; text in a
    state's colour uses `AgentGroup.textColor` / `Theme.needsInputText`, `workingText`,
    `doneText`. `Theme.sidebarFaint` is for decoration only.
- **Interface scale** (`InterfaceScale.swift`): every size in a view goes through `ui(_:)`,
  with Aster's measures at 100 % (above). The default is 130 %.
  ⌘+ / ⌘− / ⌘0 and Settings → General → *Interface size* change it, 80–180 %. New views
  must use `ui(_:)` too, or they stay small. The terminal's font size is multiplied by it.
- `TitlebarChrome.swift`: the traffic lights sit where Aster has them, centred 21.6 pt from
  the top and leading edges, and `TitlebarMetrics.leading` is where the tabs start in the
  card when the sidebar is hidden, past the sidebar button.

- `Sources/HerdrM/TabStrip.swift`: the tabs of the current space at the top of the card,
  as Aster's address bar, plus the standalone shells. One tab alone is a centred 481 pt
  pill with its icon, name, folder and state. A click on a tab only selects it, on the
  mouse's release (so a press that turns into a drag never switches tabs first; a
  double click still renames on the press), and on the selected one it gives its
  terminal the keyboard back: nothing in the bar opens ⌘K (user,
  17/12/2026: the pill used to open it, and every click on a lone tab did). Several share the bar in
  equal widths, as Safari's, the selected one in the pill, close at the leading end on
  hover; going from one to several slides (`move`). Click, close, middle-click, rename by
  double click and drag to reorder work as before. ⌘1–⌘9, ⇧⌘[ and ⇧⌘] switch tabs; ⌘W closes the tab.
  Dragging a tab moves its neighbours aside; on release the strip reorders at once and the
  tab settles from where the mouse let go. Opening and closing slide the others; after a
  close with the mouse the widths hold until the pointer leaves the strip. `TabRow` keeps
  hover and drag state, so a mouse move doesn't rebuild the tabs from the model.
- **Dragging a tab into a split** (`TabSplitDrop.swift`, HerdrKit `PaneDrop.swift`; user,
  17/12/2026: "els agents aquests també els he de poder arrossegar per posar a pantalla
  dividida"). A tab dragged down out of the bar over the terminal area splits the pane
  under the pointer, as Safari's and Xcode's editors do: the nearest side of that pane's
  card (`PaneDropZone.at`: left, right, top or bottom half; nothing in its middle third
  either way, nor on a card too small to halve, 2 × 150 or 2 × 110 pt) shows where. The
  hover is the real arrangement with a placeholder card (`SplitHover`, id
  `goat-drop-preview`): the cards make room on `move` and a translucent card (the
  floating card at 55 %, an accent wash and edge, the tab's mark and name in a pill)
  stands where the pane will be, springing from side to side; the terminals keep their
  size and are clipped by their cards (no resize per zone). The middle, the bar or
  outside the window means no split: leaving, Esc or a drop there springs everything
  back. On the drop the tab leaves the bar at once (`pendingPaneDrop`) and its panes
  join the tab on screen through `pane.move --target-pane --split right|down`; herdr
  splits only right or down, so left and top are that move and a `pane.swap`
  (`HerdrService.swapPanes`; both keep their ids within the space). The placeholder
  hands over to the real card in place (its terminal already attached by
  `keepAttached` on the first hover, so no attach flash), the moved pane gets the
  keyboard, and the terminals take their size once, after the settle. Back the other
  way, a pane's header dragged onto the bar makes it a tab of its own where it is let
  go: the bar opens a faint slot under the pointer, the split folds from the drop as a
  close does (`pendingPullOut`, `closingPanes`), `pane.move` to a new tab and a
  `moveTab` to the slot happen in one turn, and the slot becomes the tab (`TabRow`'s
  `aliases` keep its identity), with the label the tab had before it was dropped
  (`droppedTabLabels`, herdr's new-tab `label`). What is being dragged is known from
  the drag's start (`PaneDragSession`; a drop target can't read the payload before the
  drop), and the drop overlays exist only during a drag, so they never take a click.
  A mouse-up timer ends a session whose drag AppKit ended without telling SwiftUI.
  Filmed off screen against an isolated herdr: `~/Documents/Goat-publish/films/tab-split-2026-12-17`.
- Hiding the sidebar (⌘B) slides it with `move`, but the terminals don't follow frame by
  frame: `SidebarSplit` holds them at the widest size they will have (`heldDetailWidth`),
  so they are resized once, at the start of a hide or the end of a show. The sidebar's edge
  moves in whole pixels (`SidebarReveal`) and its width is rounded to one: a half-pixel
  step would resize the terminals every frame anyway.
- **Motion** (`Motion.swift`): three animations and "none", nothing else. None for
  selection, shortcuts, switching spaces, a hover coming in and anything in a terminal;
  `quick` (0.12 s ease-out) for colour and opacity; `move` (spring, response 0.28, damping
  0.86) for anything that changes place or size; `notice` once when an agent finishes or
  needs you. Animate a view's own value with `.animation(_:value:)`, never `withAnimation`
  around a change to `AppModel`, which the terminals read too. With Reduce Motion, `move` is
  nil: nothing slides. Check new motion as frames, interrupted halfway and at 80, 130 and
  180 %.
- `Sources/HerdrM/PaneHeader.swift`: the line over a terminal, after Herdr's own app:
  program icon, name, folder, and at the right end the loader (working), "Needs you"
  (blocked) or a dot (done, unread). It has its own row above the terminal (`headed(by:)`),
  never over it, and shows only where panes share the card (split tabs): one pane alone is named by the bar's pill. `headed(when:by:)` folds it without
  changing the view's structure, so the terminal keeps its session. Tabs, sidebar, ⌘K search and headers share `ProgramMark`, and tabs
  keep their icon with the status after the title.
- herdr sends no event on `cd`, so `FolderFollower` asks for the folder (`pane.get`) after
  Return is pressed in a terminal and when another pane is shown; there is no polling. A
  folder changed by anything else shows at the next snapshot or pane switch.
- The accent is the blue of macOS's default buttons, #007AFF (`Theme.accent`), not upstream's
  terracotta. Claude's creature, brand icons and status colours keep theirs.
- Claude's sessions show the Claude Code creature (`ClaudeCreature`), in the sidebar, tabs,
  headers and ⌘K search. It is Anthropic's character: the owner of this repository knows
  it and chose to keep it, in the public version too (17/12/2026). Don't swap it for the
  Claude logo, and keep its credit in the README and `THIRD-PARTY-NOTICES.md`.
- **Claude's prompt cut off at the bottom** (root cause found 17/12/2026; the earlier note
  here blamed the agents panel alone): with `"tui": "fullscreen"`, Claude Code 2.1.351
  gives the slot under the transcript (a task list above the prompt, the prompt, the
  footer, the agent rows under it, a status line) at most half the terminal's rows, but
  lets the prompt grow to a third of them (11 lines in a 33-row pane) without counting
  what else is in that slot. When the sum passes half, the slot's last rows (the end of the
  prompt with the line being typed, its border, the footer, the agent rows) are laid out
  under the last row and never drawn, and the prompt seems to stop following the cursor.
  Measured against a throwaway herdr server at 120 x 33: an idle session with Claude's
  built-in task list (`CLAUDE_CODE_ENABLE_TODO_TOOLS=1`; 6 rows) loses its footer from the
  6th prompt line, one with four agent rows from the 8th; a prompt alone never does (14
  rows of 16). While Claude works, its spinner, the task list under it and queued
  messages sit in the transcript, not in the slot. It is Claude's output: herdr's grid
  (`herdr pane read`) lacks the rows too, and Goat's grid matches it row for row, with
  Ghostty's rows, the attach PTY and herdr's `viewport_rows` all equal and the whole
  terminal view inside its card's mask (filmed off screen, frame by frame). Nothing in Goat
  to fix; don't "correct" the grid for it. Inside Goat the goat-panel mod keeps the slot
  clear: Claude's built-in task tools are off (its own tools write Goat's list) and the
  agent rows are hidden while the panel is on, and step aside while the prompt fills the
  slot when it is off (`AbovePrompt`'s `maxRows`, the room the slot has left, reaching 0).
  A mod has no hook for the prompt's height or the built-in checklist, so a session started
  with `CLAUDE_CODE_ENABLE_TODO_TOOLS=1`, or before the mod was installed, still overflows
  until it is restarted. `"tui": "default"` (Claude's inline renderer) has no such slot,
  at the cost of the fullscreen view; the user keeps fullscreen. No dim text was found in
  any of it: typed text carries no SGR and Goat draws the terminal at full opacity; the
  greys near the prompt are Claude's (queued messages `#A8A8A8` on `#323232`, their
  "Press up to edit queued messages" placeholder, `↑ n more`).
- Claude Code mods (midudev's better-claude: Image Preview, now as Goat's fork `image-preview@goat`, Sub Meter, Commit) work in Goat
  as in Herdr; checked 17/12/2026 with herdr 0.9.5 and Claude Code 2.1.351 against a
  throwaway server and an invisible copy of Goat. What they rely on:
  - Mouse motion: Ghostty reports it (any-event mode, set by `herdr … attach`), herdr passes
    it on, including the pixel reports (mode 1016) Claude asks for. Hover regions and clicks
    reach the mods.
  - Pictures: Image Preview opens its picture in a window by the pointer, because panes get
    `TERM_PROGRAM=herdr` from herdr and Claude finds herdr's terminal (`libghostty`) does not
    draw images (`kittyGraphics=no` in `claude --debug`). Herdr's own client is the same.
    Don't set `TERM_PROGRAM=ghostty` or `CLAUDE_CODE_FORCE_TERMINAL_IMAGES` for panes:
    `herdr agent attach` and `terminal attach` never send pane images to Goat (only herdr's
    full client does; 0.9.5 ignores `HERDR_ATTACH_GRAPHICS`), so the mod would think it drew
    a picture that never shows.
  - With the mod's "Preview in a window" off, its card is drawn in coloured cells, and in
    Goat's light appearance the light adapter (`TerminalColorFilter`) recolours them like any
    dark-theme output. Not fixed: the cells can't be told from Claude's own dark-theme art.
- No macOS notifications (user's decision, 17/12/2026): they are off on the user's Mac and
  the alerts reach the notch through Droppy, from a Claude Code hook outside this repo.
  Goat only plays Glass (finished) or Funk (needs you), `AgentSound`, at 40 % of the system
  level (`AgentSound.volume`; user: "baja un pelín los sonidos"), with its switch in
  Settings → General. It never asks for notification permission; `notifications.enabled` is
  no longer read. Don't bring UserNotifications back.
- New spaces as in Herdr (`newSpaceNow`): nothing asked; the open space's folder (herdr's
  `new_cwd = "follow"`) or `~`, on that space's device, "Space N", then the name in edit.
  "New Space in Folder…" (the +'s context menu) is a popover with `DirectoryPickerField`.
  Checked live against a throwaway `herdr --session goattest server`, never the user's.
- Names are edited in place (`InlineRename.swift`, `AppModel.renaming`): a space in its
  row, an agent or terminal in its tab or sidebar row. Return keeps, Esc or any click
  outside the field cancels (a local event monitor; the click still acts), then the
  visible terminal gets the keyboard back. The field takes focus a turn late, because the
  click that opened it may be focusing a terminal.
- Closing tabs, agents and spaces never asks (`AppModel.closePane`, `closeSpace`).
- **No modal windows** (user's decision, 17/12/2026: "no me gusta nada la estética, no es
  nada Apple nativo… quiero hacer esto como Herdr"). Renaming is in place, a new space is
  made at once, errors show in a banner at the foot of the window (`ErrorBanner`), the
  theme picker, "New Space in Folder…" and the full message are popovers, standalone
  terminals are in the tabs' + menu. What stays modal, and why: Add / Edit Device and the
  SSH password (several fields to type; a plain grouped `Form`, no icon header or
  subtitle) and macOS's own open panel. Don't add sheets, alerts or
  confirmations; if one is unavoidable, a popover or a plain form.
- ⌘K is Aster's palette, opened by ⌘K or the sidebar's search bar only, and ⌘K closes it
  again (`AppModel.toggleSearch`). It floats over the window (no sheet, nothing dimmed): 557 pt wide,
  its top 194.6 pt below the window's, centred on the window, a 58 pt band with a 21 pt
  field, then 34 pt rows, six in view. Esc, a click anywhere else (swallowed) or leaving
  the app closes it and gives the keyboard back to the terminal on screen.
- **Dragging to another space** (`SpaceMoves.swift`): an agent row, a tab (dragged down out
  of the bar, where it becomes a system drag) or a pane's header dropped on a space row
  moves it there running, through herdr's `pane.move` (0.9.5+). The space row under the
  drag lifts (hover wash plus the lifted look). The first pane opens a tab at the end of
  the space; a tab's other panes join it side by side, so a split tab's layout comes back
  as a row. herdr gives a moved pane a new pane id and keeps its terminal id, and closes a
  space left without panes. Goat follows the terminal: `PaneMoves.renames` finds the same
  terminal under a new id in the next snapshot (Goat's move or herdr's TUI), and
  `beginPaneMoves` / `finishPaneMoves` carry the status time, previous status, unread mark,
  completion tracker, pin, recent list, selection and the kept terminal view over.
  `AttachedEntry.id` and the agent list are keyed by terminal, so the same view stays (its
  `herdr agent attach` keeps streaming after the move: checked against a live server) and
  the row slides to its new place. A selected pane takes the selection and the strip with
  it; another space's tabs replace the strip's in one go (`.id(space)`: the tabs' own fade
  would otherwise show for 120 ms). The drag payload is `PaneDrag` (an app-only UTType,
  `com.gsubils.goat.pane`), shared with the tiles. `IsolatedMoveTests` run `pane.move`
  against a herdr started for the test (`HERDRM_E2E_ISOLATED_SOCKET`), never the user's.
- **Right panel** (`Inspector*.swift`, `SubagentPanes.swift`; reader in HerdrKit
  `ClaudeInspector.swift`, `ClaudeSubagentFork.swift`). For the selected Claude agent on
  this Mac, **Tasks**, **Agents** and **Usage** are cards beside the content card. One card system, Aster's: every one of them is `floatingCard()` with
  `Theme.cardGap` between them and to the window's edge, straight on `WindowMaterial`, no
  backdrop of their own and no dividers.
  - The bar and the terminal are one tile, `.terminal` (DetailView's `content` inside
    `InspectorHost`). herdr's split panes stay inside that tile with herdr's own layout:
    when they share it (a split, `PaneCards.swift`) the tile's card gives way (`terminalCard: false`)
    and each pane is a card of its own under the bar, the pane header shown as before.
    Merging herdr's split tree into the tiling tree was left for later: herdr owns the
    split ratios and a pane's place, and two trees would have to agree on every move.
  - The cards tile the content area (HerdrKit `CardTiling.swift`: `TileLayout`, a tree of
    rows and columns with a share per child; `TileGeometry` places it). No gaps ever: a
    card alone in a column is as tall as it. A card is dragged by its title bar
    (`InspectorTiling.grabHeight`) onto another card's edge (it takes half), into the
    middle third of a card (they swap) or within `outerZone` of the area's side (docks
    along all of it). The terminal's tile has no grab strip: its top is the bar, whose
    tabs drag themselves and the window; it moves as the others move around it or swap
    into its place. Drop targets are measured against the layout without the carried
    card, so they don't flicker as cards make room.
  - The gap between two open cards is a handle: drag (each side keeps
    `InspectorTiling.minimum`), double-click evens the split. Fold works only in a column
    and a column keeps one card open. Saved per session in `inspector.tileLayouts` (only
    non-standard ones, newest 200).
  - **A subagent opens in Claude Code itself** (user, 17/12/2026: "el chat aquest que s'obre
    en agents, per què és una simulació? El que hauria de ser és un chat de Claude Code amb
    el prompt que li ha enviat main al subagent, però que estigui dins de Claude Code").
    Goat's own chat card (`SubagentChatView`, `ClaudeAgentChat`, `TileCard.chat`) is gone;
    don't bring a native transcript view back. A click on a subagent row splits main's pane
    in herdr (`pane.split` with `env`, to the right) and types `exec /bin/sh
    "$GOAT_SUBAGENT_SCRIPT"`: the script (`ClaudeSubagentFork.script`, written to
    `Application Support/HerdrM/goat-subagent.sh` when it differs) runs `claude --resume
    <subagents/agent-<id>.jsonl> --fork-session --session-id <fork> --name <subagent>`, and
    when Claude Code exits the pane closes. The same click, or the ✕ in the pane's header
    (`PaneHeader.close`, shown only for these panes, with the subagent's name), closes it.
    What was checked with Claude Code 2.1.351 (isolated server, haiku):
    - Claude's own live subagent view ("↓ to manage", enter: "From main", the prompt, its
      work, "Message @agent…") lives only inside main's process and pane, and goes when the
      subagent finishes ("/tasks to see subagents"). Nothing opens it from outside; `claude
      agents` / `attach` are for background sessions.
    - `--resume <agent id>` finds nothing. `--resume <path>` opens the transcript, but
      without `--fork-session` it runs under main's session id (a second process claiming
      main's session, writing into `subagents/`): always fork.
    - A fork writes nothing until a message is sent: only looked at, it leaves no transcript
      and no `/resume` entry (and `sessions/<pid>.json` goes with the process, SIGTERM
      included). Talked to, it is a real session in the project's folder, named after the
      subagent, and stays (it is the user's conversation). The fork id is a hash of main's
      session and the agent id (`ClaudeSubagentFork.sessionID`, a version-8 UUID, which
      Claude accepts), so opening the subagent again resumes that conversation
      (`claude --resume <fork>`).
    - A resume is a snapshot, and a transcript cut mid-call opens as "Interrupted · What
      should Claude do instead?". So a working subagent opens from a copy without its
      unanswered calls (`ClaudeSubagentFork.settled`, in `$TMPDIR/Goat-subagents`, removed
      by the script on exit; leftovers older than a day go at the next open), and the
      script restarts Claude Code on the full transcript once `.meta.json` says
      `"finished": true`, unless something was sent meanwhile (a draft being typed at that
      moment is lost). Live tailing in a second process isn't possible.
    - The fork asks for permission as main does (user, 17/12/2026: the fork showed "auto
      mode on" beside a main that bypasses permissions). The script runs a bare `claude`,
      which knows nothing of how main was started (the user's shell function adds
      `--dangerously-skip-permissions`) and fell back to the settings' `defaultMode`. Now
      `ClaudeSubagentFork.mainArguments` reads main's command line (`sessions/<pid>.json`
      names the live process, `KERN_PROCARGS2` gives its arguments, `ProcessArguments`) and
      `permissionArguments` keeps only `--dangerously-skip-permissions`,
      `--allow-dangerously-skip-permissions`, `--permission-mode`, `--allowedTools` /
      `--disallowedTools` and `--add-dir`, with their values. They reach the script
      shell-quoted in `GOAT_SUBAGENT_FLAGS` (`eval "set -- …"`) and go after every
      `claude` it runs. A mode changed inside main with shift+tab isn't seen; no main
      process found means no flags, as before.
    - The pane is found by its Claude session (herdr's `agent_session`, reported by the
      herdr integration's SessionStart hook, `fork` included) or, until then, the pane just
      split (`SubagentPanes.opening`). `SubagentPanes.links` (UserDefaults
      `subagentPanes.links`, newest 200) maps a fork to its main and subagent: while a fork's
      pane is selected the cards stay main's (`inspectableClaudeSession`). The Agents card
      lists subagents only (user, 17/12/2026): no "main" row; back to main is the pane's ✕ or
      the open subagent's row clicked again. The fork is an ordinary herdr agent, so it
      shows in the sidebar's agent list too.
    - Test only against an isolated server, with a `claude` wrapper adding `--setting-sources
      project,local` and the herdr hook in the test project's settings (without it nothing
      reports sessions); `ClaudeSubagentForkTests` run the script against a stand-in
      `claude`.
  - **Tasks and Agents show only with something to show** (user's order, 17/12/2026: "que
    esto solo salga si hay tasks o hay agentes… si no, oculto automático… que sea cómodo").
    A card counts only what is under way or finished in the last five minutes (below):
    Tasks an open or recent task, Agents a working or recently ended subagent (main alone
    doesn't count). A session whose work all finished earlier shows neither, and a card
    whose last recent item crosses five minutes springs out; with neither, the terminal
    takes the whole width. No empty states. `CardPresence` (HerdrKit)
    decides per session and run: content must have been there `CardPresence.delay` (0.3 s)
    before a card appears, so a list made and cleared at once never flashes; what a
    session's first read finds shows at once. ✕ on either hides it in that session only,
    until something new turns up (a new task or subagent); while hidden with content, the
    bar offers it back next to `sidebar.right`. ⌥⌘I stays the global switch.
    `InspectorModel` keeps the session's arrangement with every card in it (`arranged`) and
    shows `arranged.hiding(hidden)`; an edit made while a card is out comes back through
    `restoring`, which reopens in reverse order so each card finds its neighbour
    (`TileSpot`). A change springs through `InspectorLayoutRequest`, the terminal held, as
    any other. A session seen this run shows as it was at once; one not yet seen keeps the
    cards as they are until its first read (milliseconds), so going from one session with
    cards to another never folds them away and back. A leaving card fades above the
    terminal (`zIndex`), not under it.
  - **Usage** (user, 17/12/2026: "podries posar el tercer bloc a baix d'agents l'ús de 5h i
    setmanal amb una millor interfície que la de betterclaude, però treure la informació
    d'allà"). The third card, under Agents (`TileLayout.standard`), and the only place
    the subscription's use shows: the sidebar's meter is gone. `InspectorUsage.swift`;
    the rules in HerdrKit `ClaudeUsage.swift` (`ClaudeUsageTests`); the file is the
    goat-panel mod's (below), watched by `ClaudeUsageWatcher` (a vnode source on the
    folder, no polling; `GOAT_USAGE_FILE` moves it).
    - Drawn in the sidebar's language (user, 17/12/2026, after rejecting a first design
      with thin bars: "no m'agrada gens"): one sidebar-row pill per window, "5h limit"
      and "Week limit" (`UsagePill`: `Aster.rowHeight` tall, `rowRadius`, `rowPitch`
      apart, label at `iconLeading`). The track is `Theme.itemWashSelected` (`rowPill` is
      invisible on the cards' grey); the use fills it from the left, clipped to the pill,
      as a soft tint: `itemWash` until 80 %, orange at 22 % from 80 %, `danger` at 24 %
      from 95 % (`ClaudeUsage.Level`), the only values not taken from the theme. Inside:
      the label (13, `text`), the percentage after it (13, `textTertiary`, `needsInputText`
      or `dangerText` by level, tabular), and at the right the short reset ("45m", "2h 7m",
      "2d 4h", "3d"; minutes round up; `ClaudeUsage.Window.resetText`) in 11.5
      `textTertiary`; the exact time ("Resets Thursday at 08:00") in the tooltip. Nothing
      else. A window Claude hasn't reported keeps its pill ("Not reported", empty), so
      the card's height never changes.
    - New figures spring the fill (`move`), roll the number (`numericText`) and fade the
      tint (`quick`). The reset times come from a `TimelineView(.everyMinute)` (with
      `max(context.date, Date())`: its date is the minute's start): one redraw a minute,
      on the minute, and only while the card is on screen. Past `resetsAt` a window shows
      0 %. `updatedAt` older than 10 minutes (`ClaudeUsage.staleAfter`) dims the pills to
      50 %, with "Last updated N min ago" in the tooltip (the mod writes only on a
      change, so idle figures dim too).
    - A **compact** card (`TileCard.isCompact`): stacked in a column with an open card it
      is as tall as its content (`UsageMetrics.cardHeight`, `TileGeometry`'s `compact`),
      takes no share of the column (`normalised` keeps it at 0, so Tasks and Agents still
      split evenly), has no handle beside it and never counts as holding a column open
      (Tasks can't fold beside Usage alone). Alone in a column beside other cards, or
      docked along the bottom, it fills its region as any card does (along the bottom: a
      full-width strip). It sits under Tasks and Agents (`zIndex` 0.5), so coming in it
      shows from under Agents as Agents makes room. Folded, its title bar shows both
      figures ("36% · 73%"), faded in place (`summaryVisible`); open, the pills say it.
    - **The strip** (user, 17/12/2026: "si solo hay la columna de 5h y week y no hay nada
      más, que sea como en vertical… súper estrecho… las dos barras que ocupen todo el
      height del chat… solo la x para quitarlo"). The only card beside the terminal and
      side by side with it (`TileLayout.strip`; stacked over or under the terminal it
      stays a compact card), Usage is a strip `UsageMetrics.stripWidth` wide
      (`Aster.rowHeight` plus `stripInset` each side: 43 pt at 100 %, 56 at 130 %), as tall
      as the terminal's card (`TileGeometry`'s `strip` width is a fixed length in the row:
      no handle, the terminal takes the rest). Two upright bars, 5h above Week, each half
      of the height under a ✕ band (`InspectorMetrics.headerHeight`), the rows' gap
      (`barGap`) between them: a row's pill turned upright, filled from the foot in the
      same tints, "5h 34%" at the foot and the short reset at the top, read upwards like a
      book's spine, in the pills' type; no title, no chevron. The tooltip has what the
      short labels leave out ("5h limit: 34% used", the exact reset, "Last updated…" when
      stale); stale dims as the pills do. One view for both shapes
      (`InspectorUsageCard`), so the change is a morph on the cards' spring: each pill's
      frame (and its fill's) springs between its row and its half of the strip, so it
      reshapes with the card instead of being redrawn; each reading direction has its
      own text laid out at its own length (never truncated mid-change, clipped by the
      pill), the leaving one fading at once with `quick`, the arriving one after
      `textDelay` (0.14 s), as does the title; the ✕ is one button
      (`InspectorCardHeader`'s own is hidden, `closeHidden`) that glides between the
      title bar's end and the strip's top. A first try turned the pills a quarter with
      `rotationEffect`: mid-turn they swept diagonally across the card, so it was
      dropped. While it morphs Usage is drawn over Tasks and Agents (`stripMorph`, until
      `settle`), which fade in or out under it instead of showing through. ✕ (and the
      file coming back) slides the strip out (in) through its edge of the window
      (`slide`), and the panel turned on with Usage alone slides it in from there
      (`stripIn`, `enter`: the terminal held at its final size first, so it resizes once).
      Filmed off screen in slow motion (`GOAT_SLOWMO`, below): `usage-strip-in`, `-out`,
      `-tasks`, `-interrupted`, `-close`, `-reopen`, `-open`, kept with the stills at 80,
      130 and 180 % in `~/Documents/Goat-publish/films/usage-strip-2026-12-17`.
    - It shows whenever the panel does (a Claude agent on this Mac, ⌥⌘I on) and the file
      has a window, even with Tasks and Agents hidden; then it is the strip (above);
      Tasks or Agents coming back turn it into the card again, on the cards' spring. ✕ hides it in that session (`CardPresence`, ids `["usage"]`, back when the
      file goes and comes back, or from the bar's reopen button). Layouts saved before it
      existed get it under Agents (`reopening`).
  - **What the lists show** (user's order, 17/12/2026: "a dalt els que no estan acabats…
    a mi només m'interessen els que s'estan fent i els que s'han acabat en els últims 5
    minuts"; Agents the same, and no blue "Show all" link: "no són dignes del disseny de
    la referència"). HerdrKit `RecentWork.swift`, tested in `RecentWorkTests`:
    - Order: open first (tasks in progress, then pending, each in the list's order;
      agents working, in start order), then finished in the last 5 minutes, newest first,
      with their check and a softer grey (no strike-through), then one "N done" row.
      Agents that ended count as finished whether done, interrupted or stopped.
    - Finish time: neither a task file nor a subagent says when it finished, so
      `FinishTimes` takes it once, the first time an item is seen finished, and keeps it
      for the app's run (per session, in `InspectorModel.clocks`): the item's own date
      when it has one (a task file's modification date, `ClaudeTask.modified`, read by
      `ClaudeTaskFolder`, which is when TaskUpdate wrote "completed"; a subagent's last
      record, `lastActivity`), else the moment seen if the session had been read before,
      else (first read, transcript-replayed lists) long ago, so work already done when
      the app opened isn't shown as recent. A later edit of the file doesn't move it; a
      task reopened loses it.
    - One timer: `InspectorModel.refreshWork` publishes `work` (`RecentSessionWork`) and
      schedules a single `DispatchWorkItem` for `nextChange`, when the next finished item
      crosses 5 minutes; no polling, nothing per second. It also feeds `CardPresence`
      (open + recent ids), so the same wake hides a card that has nothing left.
    - Rows in the sidebar's language (user, 17/12/2026: "estàs molt fora de tu"; exact
      tokens, nothing invented): `panelRow` is a sidebar row, `Aster.rowHeight` pill
      (taller only for a second line) `rowPitch` from the next, `rowRadius`, mark at
      `iconLeading` in an `iconBox`, title after `iconGap` in 13 regular. The task in
      progress and an open subagent take `itemWashSelected`, hover `itemWash`; no blue
      block. Marks are 12 pt, one spinner (`RowSpinner`, `AgentGroup.working`'s colour), a
      check in `AgentGroup.done`'s, a thin circle for pending. Second lines (blocked by,
      a subagent's time, tools and tokens) are 11.5 `textTertiary`; an agent row is two
      lines, its activity a third only when open. Headers (`InspectorCardHeader`) are the
      sidebar's section titles: 11 semibold `textSecondary`, no icon, the short state in
      `textTertiary` (never blue), one line (`fixedSize`; the state gives way in a narrow
      card).
    - "N done" (`InspectorDisclosureRow`, shared by both cards, as Finder's sidebar
      sections or Reminders' Show Completed): a row like the others, a `textGhost`
      chevron in the marks' column that turns, "N done" in `textTertiary` in the titles'
      column, the rows' hover wash, never blue. Shut by default and not remembered (`@State`; the card body
      is keyed by session, so another session starts shut). The card keeps its tile's
      size: opening it grows the list inside the card's scroll.
    - Motion (`InspectorFoldingList`, one `ForEach` keyed by item with the "N done" row
      in it, `.animation(Motion.move, value:)` on the list's own ids, the toggle in
      `withAnimation(Motion.move)` on local state, never on `AppModel`): a row that
      becomes finished, reopens or folds slides there lifted (`InspectorTravel`: solid
      in the card's colour, above the rows it crosses, settling with `quick`); a change
      between pending and in progress doesn't lift, so the row that rises passes under
      the lifted one. Titles swap without a cross-fade ("Writing…" to "Write…"). The
      "N done" row has the card's colour behind it and sits above the rows, so a row
      crossing 5 minutes slides under it as only the number rolls; older rows fade in
      from under it. With Reduce Motion nothing slides.
  - Card and handle drags track their gesture with `@GestureState`: a drag SwiftUI cancels
    without `onEnded` lets go of its state, as do another session (`resetKey`), the panel
    turned off and the cards disappearing.
  - Animations are explicit (`withAnimation` on the layout's own `@State`, never around
    `AppModel`; no implicit `.animation(value:)` over the cards). The terminal tile's
    inner frame is `heldTerminal` during any change: the smaller of before and after,
    taken at once, and the final size after `InspectorTiling.settle`, so the terminal
    never resizes on an animation frame nor spills out of its card. The held size is also
    capped by the card's frame as drawn: a window shrinking during the settle would
    otherwise leave the terminal's last rows under the card's edge. Letting go of a
    carried card hands over without animation (an animated hand-over rebuilt the cards
    for a few frames, seen in the films); only the wash fades.
  - Global on/off in `inspector.visible` (⌥⌘I, the bar's button, View menu): off is the
    plain Claude Code view, the content card alone as without the panel. The tile keeps
    one view in both states and is first in a stable order, so it's never rebuilt.
  - Claude Code mod `goat-panel` (`Integrations/claude-code-mod`, marketplace
    `.claude-plugin/marketplace.json` at the repo root, "goat"). Test it with
    `claude plugin test Integrations/claude-code-mod`. Installed for the user from the
    local marketplace `~/Developer/herdrm`, with `sub-meter@better-claude` disabled (this
    mod draws the meter now) and `CLAUDE_CODE_ENABLE_TODO_TOOLS` removed from the user's
    settings (the mod's task tools replace the built-ins in Goat); Claude sessions load it
    when restarted.
    - Panel signal: `ClaudePanelSignal` writes `{ "enabled": <inspector.visible> }` to
      `Application Support/HerdrM/claude-panel.json` on every change and `false` at quit
      (`GOAT_PANEL_FILE` overrides the path, for test copies). In panes with
      `HERDR_ENV=1` the mod stats it every 2 s and, while on, hides Claude's agent rows
      under the prompt (`ui.render` `AgentRow`, `isHidden`). While off, the rows show
      until the prompt fills the slot under the transcript (`AbovePrompt` `maxRows` at 0),
      then step aside and come back once they fit with a row to spare (see "Claude's
      prompt cut off at the bottom").
    - Usage file, for Goat to show: every Claude session with the mod (in Goat or not)
      writes `~/Library/Application Support/HerdrM/claude-usage.json` when the account's
      rate-limit windows change (`$.session.usage()` at start, `session.measure`), temp
      file + rename, `GOAT_USAGE_FILE` overriding the path:
      `{ "fiveHour": { "percent": 36, "resetsAt": "2026-12-17T15:40:00Z" }, "week": {
      "percent": 72.5, "resetsAt": "2026-12-20T07:00:00Z" }, "updatedAt":
      "2026-12-17T12:00:00.000Z" }`. `percent` is used, 0 to 100 with at most one decimal;
      `resetsAt` (ISO 8601) may be missing, and so may a window Claude hasn't reported.
      `updatedAt` is when a session last saw a change, not a heartbeat: past `resetsAt` a
      window counts as 0 %.
    - Footer: inside Goat no usage meter; outside it, a meter like sub-meter's (both
      windows, else the fuller, else without bars). Everywhere the hints
      "(shift+tab to cycle)" and "esc to interrupt" are dropped.
    - Task list: Claude Code draws its built-in task tools' checklist above the prompt and
      no mod hook reaches it (ctrl+t is the global `showExpandedTodos`, and a new list
      opens again). So the built-ins stay off (no `CLAUDE_CODE_ENABLE_TODO_TOOLS`, the
      default) and, only where `HERDR_ENV=1`, the mod registers its own TaskCreate,
      TaskUpdate, TaskList and TaskGet (`hooks/tasks.ts`; the model sees
      `mcp__goat-panel__Task*`, schema in the prompt, not deferred). They write the
      built-ins' format in `~/.claude/tasks/<session>/<id>.json` (`{ id, subject,
      description, activeForm?, status, owner?, blocks, blockedBy, metadata? }`, temp
      file + rename, ids from `.highwatermark`, calls one at a time; `GOAT_TASKS_DIR` or
      `CLAUDE_CONFIG_DIR` move the root), which `ClaudeTaskFolder` reads unchanged. Their
      transcript rows draw nothing (`ToolUse`/`ToolResult` hooks) unless a call fails or
      ctrl+o expands it. Outside Goat Claude has no task tools, as stock.
    - Keeping the list current (inside Goat only): the first prompt of each conversation,
      and the first after `/clear` or a compaction, carries `STANDING` (`hooks/tasks.ts`)
      as unseen `prompt.submit` context: multi-step requests become tasks, statuses move
      the moment work starts or ends, no stale task at turn end. The tool descriptions
      say the same. `prompt.compose` and `prompt.context` would be the system-prompt
      route, but neither fired for a mod in 2.1.351 interactive sessions. The mod also
      tracks background agents itself: an `Agent` call that answers `async_launched`
      from the main conversation adds a task (subject = the agent's description,
      `metadata.goatAgentId`, in_progress); `agent.report` completes it, and each prompt
      completes any tracked task whose agent `$.agent.list()` no longer shows running
      (stopped, lost, resumed session). No turn is blocked or added.
    - The permission-mode label has no hook or setting either (engine-drawn; a
      `PromptHint` tree replaces only the hint after it), so it stays. Rechecked
      17/12/2026 for "⏵⏵ bypass permissions on" (2.1.351, haiku, a throwaway herdr server
      and project, `--setting-sources project,local`): every permission mode draws its
      own label ("⏸ manual mode on", "⏵⏵ accept edits on", "⏵⏵ don't ask on", "⏵⏵ auto
      mode on", "⏵⏵ bypass permissions on"), so no mode is both bypass and unlabelled.
      `--dangerously-skip-permissions`, `--permission-mode bypassPermissions` and
      `--settings <file>` with `permissions.defaultMode: "bypassPermissions"` all show the
      bypass label; the same `defaultMode` in project or local settings is ignored (starts
      in manual mode). `skipDangerousModePermissionPrompt` only skips the warning dialog;
      `statusLine`, `CLAUDE_CODE_ACCESSIBILITY` and the other `CLAUDE_CODE_*` variables in
      the binary leave the label (`CLAUDE_CODE_FOOTER_INDICATOR` is an internal session
      indicator). What's left is Goat painting over that row of the terminal, not done:
      it would have to find the row in Claude's output, would hide the mode when it is
      changed with shift+tab, and breaks with any change to Claude's footer.
  - Claude Code mod `image-preview` (`Integrations/claude-code-image-preview`, same "goat"
    marketplace): a vendored fork of midudev's Image Preview 0.2.6 (better-claude, MIT;
    its LICENSE and authorship kept). Only the hover window differs: at most 320 points on
    its longest side (`WINDOW_SIZE` in `hooks/register.tsx`, passed as
    `IMAGE_PREVIEW_SIZE`) and 40 % of the screen's height, centred on the pointer with its
    bottom edge 10 points above it (under it, centred, where there is no room), clamped
    to the screen, with a 120 ms fade-in on macOS (`hooks/window.ts`; Windows and Linux
    got the same size and placement, not run there). Upstream's was 800 points, up and
    to the right, and covered the screen. Installed for the user as `image-preview@goat`
    with `image-preview@better-claude` disabled (never both: two previews). Test with
    `claude plugin test Integrations/claude-code-image-preview` and
    `node --test Integrations/claude-code-image-preview/test/` (on macOS it runs the real
    JXA script with a made-up pointer, screen and scale and prints the panel's frame, no
    window shown). To take an upstream update, diff its `plugins/image-preview` against
    this folder and keep the window changes. Sessions load it when restarted.
  - Sources, Claude Code 2.1.351: tasks in `~/.claude/tasks/<session>/<n>.json`
    (the goat-panel mod's task tools inside Goat; Claude's own TaskCreate/TaskUpdate when
    `CLAUDE_CODE_ENABLE_TODO_TOOLS=1`); with no folder,
    replayed from the transcript (TaskCreate/TaskUpdate, or the last TodoWrite).
    `CLAUDE_CODE_TASK_LIST_ID` (shared team lists) is not followed. Subagents:
    `subagents/agent-*.meta.json` + `.jsonl`; tokens are the latest reply's `usage` sum,
    which equals Claude's own `totalTokens`. Main status from `sessions/<pid>.json`.
  - Read-only and incremental (`JSONLFollower`: byte offset, restarts on a rewritten file;
    `api-request*` lines skipped). A 33 MB transcript is read once in about 0.3 s on a
    background queue, then only what's added. FSEvents (0.15 s) on the session's project
    folder, `sessions` and `tasks`, or on `~/.claude` until those exist. The refresh that
    first finds the transcript reads everything once (session file included): Claude writes
    `sessions/<pid>.json` at launch, before the transcript, and while only `~/.claude` was
    watched that change was never seen, so main showed "not running" and its subagents
    "Stopped" until the status changed. Hidden panel or
    another selection: nothing is watched. The stream retains the worker (context
    `retain`/`release`), so a callback in flight never meets a freed worker; the model's
    `deinit` calls `stop()`, which ends the stream on the worker's queue.
  - Pictures: Debug build, then `GOAT_INSPECTOR_SNAPSHOT=<folder> HERDRM_TEST_MODE=1
    build.noindex/Build/Products/Debug/Goat.app/Contents/MacOS/Goat`. It renders
    offscreen from made-up data (no window shown, no Dock icon) and quits; the Debug
    config defines `DEBUG` for it. Offscreen there is no desktop behind the window, so the
    pictures put a soft wash under `WindowMaterial`'s veil in its place; the app itself
    draws nothing there. Never point it at real conversations. `film/` holds layout
    changes and a whole carry frame by frame (every 40 ms, real SwiftUI animation
    offscreen): look at them after touching the cards' motion. The lists' films
    (`tasks-complete`, `tasks-fold`, `tasks-fold-open`, `tasks-fold-first`, `done-open`,
    `done-close`, `done-open-interrupted`, `agents-finish`, `agents-fold`) capture only
    the cards' column, since a whole window takes longer than a frame to capture, and
    write each frame's real time in `<name>.times` (about 50–70 ms apart). Usage has stills
    (`usage-stacked`, `-high`, `-stale`, `-partial`, `-folded`, `-bottom`, and the strip:
    `usage-strip`, `-strip-high`, `-strip-stale`, `-strip-partial`, light and dark) and
    films (`usage-appear`, `usage-fold`, `usage-change` and the strip's, light and dark,
    the column only; `usage-strip-out-window` and `-open-window`, the window).
    `GOAT_SLOWMO=5` (Debug builds only, `Motion.slowMotion`) plays every animation and
    `InspectorTiling.settle` five times slower and films frames 16 ms of real time
    apart, since a frame takes longer to capture than the spring's real speed allows.
    `GOAT_INSPECTOR_SNAPSHOT_ONLY=lists` renders the lists alone (a few seconds), `=usage`
    the Usage card alone, and
    `-interface.scale "<real>1.8</real>"` another interface size without saving it (a
    plain number arrives as a string and is ignored).
- **Return waits for Claude's turn to end** (HerdrKit `TurnWait.swift`, tested in
  `TurnWaitTests`; app `TurnWaitCenter.swift`, the hook in `LineBreakTerminalView.keyDown`).
  User, 17/12/2026: "si envies un missatge per l'input de Claude Code, que no faci la gestió
  aquesta rara d'enviar-se enmig de la tasca… sinó que s'esperi a que et doni la resposta i
  raoni… Sense interfície ni botons ni res rar, però corregir-ho de forma nativa a Goat".
  Claude Code 2.1.351 slips a message sent mid-turn into the running turn at the next tool
  round ("The user sent a new message while you were working"; transcript
  `queue-operation` enqueue, then remove `absorbed_mid_turn`). No cleaner route (checked):
  `chat:queueSubmit` (⌃X ⏎) is absorbed the same way, no setting changes it, and a mod's
  `prompt.submit` hook has a 10 s budget (it can't hold a prompt for a turn); dropping the
  prompt and resubmitting it with `$.prompt.submit` loses pasted images and `@` mentions
  and frames it as the plugin's. So Goat keeps the key:
  - Fail-safe first (after build 672 broke Enter, below): a Return is held only when every
    source agrees Claude is in a turn; anything unknown, unreadable or idle lets it through
    at once, as before Goat touched Return. Settings → General → "Wait for Claude's turn on
    Return" (`turnWait.enabled`, default on) turns it all off; turning it off drops any
    hold (the text stays in the box).
  - What "in a turn" means (`TurnWait.inTurn`): Claude's own state in
    `~/.claude/sessions/<pid>.json` (`ClaudeState`) says `busy` or `waiting` (question,
    permission prompt) AND the transcript has a turn open (`ClaudeTurnTracker`: a prompt
    opens it, `turn_duration` or "[Request interrupted by user" closes it). Neither alone:
    `busy` stays on while a background agent runs after the turn ("Waiting for 1
    background agent to finish"), when Claude takes a new prompt at once; with a background
    command the file says `shell` (unknown, so no); an open transcript alone can be a turn
    that ended without its mark. No process file (another machine, a session herdr doesn't
    report, a file gone) means no. At the press herdr must also say working or blocked
    (`TurnWait.holds`): its idle, done or unknown lets the Return through, even for its
    200 ms idle between two tool calls (then it goes to Claude as it always did). The file
    and transcript are read at a press, and watched (vnode) while a Return is held.
  - A plain Return (or keypad Enter; no ⇧ ⌥ ⌃ ⌘, no IME composition) in a Claude agent's
    terminal while it is in a turn (`holds`) is not given to the terminal (its key-up
    neither): the text stays in Claude's box as typed. herdr's `pane.read` (`recent`, 80
    rows, `strip_ansi: false`) is read at once and `ClaudePromptBox.read` finds the box:
    the `❯` line with a no-break space after it (transcript prompts have a plain space)
    under a `─` rule, down to the next rule; grey or faint text in it (a suggestion) is no
    text. Typed text arms the hold; an empty box (a draft just typed may be late to draw:
    two retries 80 ms apart), a `/` command (Claude's own, some run at once), a list open
    for `/` or `@` (rows touching the box: under it inline, over it fullscreen) or no box
    (a question drawn, or a read that failed) get the Return at once with `pane.send_keys
    enter`, as before.
  - Armed (`TurnWait.step`): waits while `inTurn` (herdr's flicker doesn't end it), then
    for no key for `typingQuiet` (1.5 s), all held for `settle` (1.5 s); then reads the box
    again: text there gets `pane.send_keys enter` (one Return sends everything typed
    meanwhile), an empty box (or only a suggestion) drops the hold, an open list or no box
    waits (`recheck` 2 s, or the next change) and gives up after `boxPatience` (10 s).
  - A question while held: Claude 2.1.351 draws it over a non-empty box and won't take an
    answer ("Send or clear your message to answer · ctrl+s to stash"; a plain Return there
    would queue the text into the turn). So Goat stashes the text (`pane.send_keys
    ctrl+s`) as soon as Claude says `waiting`, the question is answered as usual, and once
    Claude moves on, ⌃S on the empty box brings the text back (`restore`; if new text was
    typed meanwhile it isn't pressed, and the old text stays in Claude's stash). A Return
    at a question is held for the few milliseconds the box takes to read, then forwarded
    when no held text is there (Claude says `waiting` seconds before the question is drawn:
    a Return let through then went into the box and the turn).
  - Return again while armed (`TurnWait.again`): nothing more while `holds` says so; as
    soon as it doesn't (turn over, or any doubt) it goes through as usual and drops the
    hold. A press still being decided or sent for more than `stuckAfter` (3 s: herdr slow
    or gone) lets the next Return through too. There is no "send now anyway" double press (simpler,
    and a habitual double Return would steer by accident): Esc interrupts the turn, and
    the held text goes as soon as it has ended.
  - Any key in a held terminal reads the box `clearCheckDelay` (0.4 s) later: emptied
    (⌃U, ⌃C, ⌫, Esc twice) drops the hold (not while stashed). A hold is keyed by terminal
    (`TerminalTyping.key`, `<device>-<terminal>`) and the pane id is looked up at each use,
    so switching panes or moving one to another space (new pane id, same terminal) keeps
    it; an agent gone for `lostAfter` (30 s) drops it. Nothing is stored: if Goat quits,
    the text just stays in Claude's box.
  - No UI at all. `Logger` (`com.gsubils.goat`, category `turn-wait`) notes each press,
    arm, pass, stash, restore and release. The old prompt queue (bar icon, count, card,
    sidebar badge, ⌘⏎) is gone; its stored `promptQueue.queues` / `promptQueue.homes` are
    removed at launch.
  - Checked 17/12/2026 (Claude Code 2.1.351, haiku, inline and fullscreen views) against a
    throwaway herdr server, with an invisible copy of Goat whose probe pressed real keys in
    the terminal view (the view's own `keyDown`): a Return mid-turn stayed in the box and
    went in once, as a new prompt, 1.5 s after `turn_duration` (no `queue-operation`), with
    the pane switched away and moved to another space meanwhile; a permission prompt and
    an `AskUserQuestion` over a held draft were answered with Return and the draft went
    after the turn; Return at an idle Claude and at a question without a hold went through
    at once; an empty Return mid-turn passed; ⌃U dropped a hold; typing after the turn
    ended delayed the send and went with it. `pane.read` keeps SGR only with
    `strip_ansi: false` (the CLI's `--format ansi` strips it; `--ansi` keeps it).
  - Build 672 (ceb5791) broke Enter in the user's main session ("no puede enviar con
    Enter, se quedan bugeadas"), found 17/12/2026: that session runs background agents most
    of the day, so after each turn its process file said `busy` and herdr `working`, and
    Goat held every Return there until all agents had finished. The real log (pid of
    `/Applications/Goat.app`) shows holds on that one pane only; the other entries quoted
    from the log came from the test probe (`turnwaitprobe`), and the user's other sessions,
    idle, passed (a session started under 672 took its first prompt). Reproduced in the kit
    with 672 (held, prompt left in the box) and fixed (passes, Claude answers at once).
  - Checked again 17/12/2026 with the fail-safe rules, Claude Code 2.1.351 with the user's
    plugins (goat-panel, image-preview…) and prompt suggestions on, fullscreen view, three
    sessions: Return during "Waiting for 1 background agent" passes; a Return mid-turn is
    held and sent after `turn_duration`, also in a session reopened with `--resume` (same
    session id, new process file) and with Goat restarted mid-turn; idle panes pass; with
    the process file gone a Return passes (Claude absorbs it into the turn, as natively);
    the setting off passes, and turned off mid-hold drops the hold; a permission prompt
    over a held draft (goat-panel TaskCreate) still stashes, answers and restores. The faint
    "Try …" suggestion reads as an empty box and the grey `❯` mid-turn doesn't hide typed
    text (`testTheUsersScreens`).
  - Left as is: herdr's idle at the press (between tool calls, or its 22 s once before a
    permission prompt) lets a Return go natively into the turn; on another machine nothing
    is held; bash mode (`!`) and memory (`#`) lines are held like any text.
- `Sources/HerdrM/WorkspaceSidebar.swift`: the pinned tiles, spaces with a colour, agents
  of every space in one flat list, most urgent first (needs input, done, working), idle
  ones folded into an "Idle 3" row at the end (`sidebar.idleCollapsed`); no status headers
  (user, 17/12/2026: the old grouped list "no está a la altura de la app"; two layouts were
  rendered and this one chosen). A row (`AgentRow`) leads with the agent's own title, then
  its space as a dot in the space's colour and a quiet name, which truncates first; the
  time shows only for needs input (how long it has waited) and done (since when); the state
  is a mark at the end (orange !, spinner, green tick, faint dot), and a needs-input row's
  title is a touch heavier. Idle rows are quieter. The Agents header says "N needs you" in
  orange. Search is ⌘K, or the search bar at the sidebar's top. The list is one flat `ForEach` keyed by
  terminal (`AgentListItem`), so an agent changing state or space slides to its new place
  as itself, lifted above the rows it crosses (the lift is solid from the first frame and
  fades out with `quick`), with all its marks kept in the row (only the shown one visible;
  the spring of a mark's swap is scoped to its opacity and scale). The working mark is
  `RowSpinner`, the CA `WorkingSpinner`'s layer, so all loaders turn together and the app
  does no work per frame; SwiftUI moves its frame with the row's spring (checked frame by
  frame). Don't bring back a SwiftUI loader (`TimelineView`, `repeatForever`): it redraws
  the whole window every frame (see Performance). Counts
  roll; nothing animates on the first drawing. Times are only known from when the app
  opened. The list's foot fades instead of cutting the last row.
  Spaces reorder by dragging (`SpaceList`, rows on `RowMouseHost`, AppKit so the press never
  moves the window): the same stand-aside and settle as tabs, within the space's device.
  Spaces and Agents split the height by `sidebar.spacesShare` (a proportion, half by
  default). The Agents header row is the divider (`SidebarListSplit.swift`, an AppKit
  handle over the whole row; user: "esta pestaña tiene que ser como un separador"): resize
  cursor, a short grabber that fades in on hover and brightens while dragging, no line or
  pill (the sidebar isn't cards); drag to move live, double click to reset (animated).
  Heights come from the share alone, never from the lists' content, so collapsing Idle or
  a new subagent moves nothing.
- No usage meter in the sidebar (17/12/2026): the subscription's use is the right panel's
  Usage card (above), its only place. The sidebar's foot is the bottom bar alone.
- The terminal font is JetBrains Mono Medium, as in Herdr, and fixed. Its TTFs and OFL are
  in `Resources/Fonts`; `registerBundledFonts` registers every bundled TTF. Medium goes to
  Ghostty by style name (`TerminalDefaults.face`).
- Menu Go: Back ⌘[ and Forward ⌘] (above), then ⌥⌘] / ⌥⌘[ next and previous agent in the
  sidebar's order (`selectAgent(offset:)`; ⌘] / ⌘[ until Back and Forward took them,
  17/12/2026, as in Safari, Arc and Dia), ⌃1–⌃9 spaces. A ⌃ number with no space has no
  menu item, so it reaches the terminal. On a Spanish keyboard macOS turns ⌘] / ⌘[ into
  ⌘´ / ⌘ñ, as the menu shows.
- Split panes without the keyboard are `veiled`: the terminal's background at 30 % over
  them (`PaneVeil`). It replaces upstream's whole-pane opacity.
- No Keychain secret is read at launch or on opening Settings: an ad-hoc build is a new
  app to macOS each time, so every read asks. Keep new reads behind what needs them.
- `Sources/HerdrM/Subagents.swift` lists a local Claude Code agent's working subagents
  under it. `ClaudeSubagentReader` (HerdrKit) says which work: not `finished`, not ended
  by "[Request interrupted by user", and written to since the session's process started.
  FSEvents on `~/.claude/projects` triggers it. Read-only, metadata only; subagents of
  workflows (`subagents/workflows/`) carry no end mark, so they are left out.
- ⌘T opens a persistent terminal in the current space, with no dialog; with no space, it
  makes one (its first pane is the terminal).
- Removed at the root, interface and code: Machine Stats (the CPU / RAM / disk line, its
  panel and sampler) and the Project panel (the cube, its probes, classifier and store).
  When merging upstream, keep them out. The warning that a Linux host had no room for
  another agent (`HostCapacity`, `HostSample`) went later with New Agent. `projects.json`
  in Application Support, if an older build wrote it, is no longer read.
- Also removed at the root, as this Mac doesn't use them: the iPhone app and all it needed
  (`HerdrMobile`, `HerdrSSH`, the relay and its pairing, the chat transcripts). Keep them
  out when merging. Tailcat too (`HerdrTailcat`, a whole Go
  runtime that started with the app): other machines are reached over SSH. Data an older
  build left is neither read nor deleted: the Keychain items of services
  `sb.moe.herdrm.relay`, `sb.moe.herdrm.tailcat-token` and `sb.moe.herdrm.tailcat-client-key`,
  and `relay-phones.json` in Application Support.
- The user's cleanup of 16/12/2026, for an app that is as light as it can be: also gone
  are Agent Usage, grazr (accounts, sync, automatic model switch) and the plugin actions
  only grazr's window used, upstream's sidebar lists and grouping by space, Chinese and
  the language picker (the strings catalog went with it: the English text is the code's),
  and the symbol table in the shipped executable (`strip -x`; the `.dSYM` keeps it). Keep
  them out when merging upstream. Staying, by the same decision: SSH devices, Claude's
  conversation history and the agents' sound (Files stayed too, until 17/12/2026). Mounted terminals are not limited:
  every pane opened stays attached, as upstream does. Settings those features saved
  (`sidebar.classicLists`, `sidebar.groupBySpace`, `sidebar.showUsageStats`, `grazr.*`,
  `app.language`, a recent launch's `grazrAccountID`) are ignored, and the app opens with
  them.
- No Files (user's decision, 17/12/2026: "todo esto iría fuera. cueste lo que cueste.
  vamos a simplificar al máximo esta app"). The two-pane file manager (Local beside a
  device, → / ← transfers, Name / Size / Modified) is gone at the root: its views and
  model, the folder button at the right of the tab bar, `AppModel.DetailMode` (the right
  pane is always the terminal), and in HerdrKit `DeviceFileService`, `DeviceFileSort`,
  `DeviceFileTransferBatch` and their tests. It saved no settings. What stays for remote
  machines: SSH devices and their terminals, the New Space folder picker
  (`DirectoryPickerField`, `listDirectories`) and dropping or pasting files into a remote
  terminal, which upload through `SSHTunnel.uploadFile` / `uploadDirectory`, not the file
  manager. Keep it out when merging upstream.
- The second cleanup of 17/12/2026 (same order: "simplificar al máximo esta app"), one
  commit each. Keep them out when merging upstream:
  - The ⌃Tab pane switcher and its panel (`PaneSwitcher.swift`'s layer and key monitor,
    `RecentSwitcher`, `RecentPanes.ordered`, `AppModel.switcherEntries`). Agents are
    reached with ⌥⌘] / ⌥⌘[ (⌘] / ⌘[ then), ⌃1–⌃9 and ⌘K; ⌃Tab now reaches the terminal. `recentPanes` stays:
    a tab or space opens on the pane last used in it. `PaneSwitcher.swift` keeps only the
    row views ⌘K uses (`PaneRowLabel`, `RowTrailing`, `KeyHint`), left in place for merges.
  - Windows hosts: `SSHRemoteAPIBridge` (`herdr remote-api-bridge` over SSH), the
    PowerShell probes, `SSHTunnel.RemotePlatform`, the Windows attach command and the
    Windows guard in `ClaudeTranscriptStore`. SSH devices are macOS or Linux: the tunnel is
    an OpenSSH stream-local forward to `$HOME/.config/herdr/herdr.sock`.
  - The local shell split beside an agent (⌃⇧D / ⌃⇧S, `SplitContainer`, `shellSplitAxis`,
    the split's ratio, focus side and resize items). herdr's own split (⌘D, ⇧⌘D) stays;
    ⌥⌘ arrows move between its panes, and `SplitFocusTracker` now only follows clicks into
    another pane of a tab layout. `terminal.splitRatio` is no longer read.
  - Terminal settings beyond theme and size: font family, weight, line spacing, thin
    strokes, mouse reporting, copy on select and *Import from Ghostty…* (with
    `GhosttyConfig` and its importer; theme files are still read). Fixed, as they were by
    default: JetBrains Mono Medium, line height 1.0, no font thickening, copy on select to
    the clipboard, and mouse reporting on (Claude Code's hover needs it; Shift still
    selects locally). Settings → Terminal keeps theme, size and Option as Meta; tab panes are
    Terminal › Show Tab Panes (⇧⌘L) only.
    `terminal.fontName`, `.fontWeight`, `.lineSpacing`, `.thinStrokes`, `.mouseReporting`
    and `.copyOnSelect` are no longer read.
  - Named herdr sessions on SSH devices: `Device.sessionName`, the session field and
    *Find Sessions* in Add / Edit Device (`SSHSessionField`), the remote scan and the
    remote `HERDR_SOCKET_PATH` export. An SSH device talks to the host's default session;
    a `sessionName` an older build saved in `devices.json` is ignored. Local named sessions
    are still discovered as extra Local devices (`HerdrSessionDiscovery`).
  - The "All Devices" filter: the footer's device card and its popover (`DevicePopover`,
    `showDevicePanel`), `deviceFilter` / `setDeviceFilter` and the `device.filter` default.
    Every device's spaces and agents are always listed. The footer shows each device as an
    button in the Aster bottom bar (`MachineButton`, `MachineCard`), between Settings and +.
  - Grouping a repository's worktrees under its main checkout in Spaces (`WorktreeGroups`,
    the indented rows, block moves). Spaces list in herdr's order and move one at a time
    through `WorkspaceReorder.plan`. `WorkspaceInfo.worktree` is still decoded.
  - Brand icons beyond the ones Goat shows: `Resources/AgentIcons` keeps only
    `codex-color.svg` and `Resources/OSIcons` only `apple.svg` and `linux.svg`. Claude is
    the creature (drawn in code), any other agent kind gets the `terminal` symbol, every
    Linux distribution gets Tux, and anything else the generic machine symbol.
  - `Tests/TerminalColorFilterTests.swift`, upstream's tests for the light-mode adapter, which
    no target built. The adapter itself (`LightTerminalANSIAdapter`) stays: the default
    theme's light palette is derived through it, and it rewrites dark-designed RGB output
    (Codex's `48;2;30;30;30` box, dark diff backgrounds) so it stays readable on white.
    Ghostty's catalog themes don't cover that: they fix the palette, not 24-bit colours.
- The polish of 17/12/2026 ("acaba de perfilar toda la app… cosas que no son
  necesarias"): Settings is two panes, General (theme, interface size, sound, and since
  the turn-wait fix "Wait for Claude's turn on Return") and
  Terminal (theme, size, Option as Meta, off by default so Spanish and German layouts type @ [ ] { } with Option). Gone: the About pane (the app menu's About Goat
  is the same panel), the tab-panes switch (it was the View menu's Terminal › Show Tab
  Panes, ⇧⌘L, twice), *Use herdr status symbols* (with the calmer agent list only ⌘K
  still drew them; `sidebar.statusSymbols` is no longer read), and the helper lines that
  explained what the controls already said (Droppy, the terminal theme following the
  app's, ⌘+ / ⌘− / ⌘0, Option-as-Meta's escape sequences). Menu items are title case.
  Then, on the user's decisions: ⌘K's rows show needs input by the orange mark alone (no
  "needs input" text), and the Terminal menu moves between panes only with the ⌥⌘ arrows
  (Focus Left / Right / Top / Bottom); Next / Previous Pane (⌃⇧ arrows,
  `AppModel.focusPane(offset:)`) are gone, and ⌃⇧ arrows reach the terminal.
  Context menus, toward none: the tab bar's + is a plain click (New Terminal) and New
  Standalone Terminal (one per device) is in the File menu; pinned tiles, agent rows and
  the theme list have none (an imported theme shows ✕ on hover, `ThemeListRow`). Still
  there, on purpose or not yet decided: the terminal's right-click (the standard text menu:
  Copy, Paste, Look Up), a tab's right-click (`TabMouseHost.menu`) and the Spaces +
  (New Space on a device, New Space in Folder…).
- No New Agent (user's decision, 17/12/2026: "todo esto lo veo super innecesario"), as in
  Herdr: agents are born in a terminal. ⌘T or the tabs' + opens one, the user types
  `claude` (or any kind), and herdr's detection turns the pane into an agent. Gone with it:
  the sheet, ⌘N, the Agents section's +, the menu items, Settings → Agents (launch
  arguments, YOLO mode, binary paths), the Recent launches, the installed-agents lookup and
  the low-memory warning before a launch. `agent.launchArgs`, `agent.bypassDefault`,
  `agent.binaryOverrides` and `newAgent.recent` are no longer read. The agents' manifests
  are still loaded, for attachments. `HerdrService.startAgent` stays only for the SSH e2e
  test. Don't bring a launcher back.
- English only, the user's standing order of 17/12/2026 ("solo quiero idioma inglés, no
  pongas más"): no translations, no `.xcstrings` or other strings catalogs, no `.lproj`
  folders and no language picker or setting. New text is written in English in the code.
  `CFBundleLocalizations` lists `en` alone.
- The bundled `SymbolsNerdFontMono-Regular.ttf` stays although libghostty embeds a Nerd
  Font: that one is 3.4.0 and proportional, this one 3.5.1 Mono, with more icons.
- A snapshot that changes nothing publishes nothing (`DeviceSessionState` is Equatable),
  and the conversation history polls every 10 s with the drawer closed, fetching at once
  when the selected agent changes state (`agentStatusChanged`). Open, it polls every second.
- Small hooks for these in `AppModel`, `ContentView`, `SidebarView` and `HerdrMApp`
  (`git diff v0.7.4`).
- No app test target (17/12/2026): upstream's windowed UI tests (`HerdrMTests`, about
  5,000 lines that opened windows and took the focus) are gone, with `make uiux-test`,
  `make release`, `CONTRIBUTING.md` and `docs/ACCESSIBILITY.md`. Logic worth a test goes
  in `Packages/HerdrKit` with a unit test (`make kit-test`). Two rules from the old
  accessibility page still hold: every control has its own VoiceOver name (never its
  symbol's), and the terminal keeps exposing its text, selection and caret for dictation
  and autocomplete tools.
- Build with `scripts/local-build.sh` from a normal terminal (XcodeGen lives in
  `build-tools/`, ignored by git), then replace `/Applications/Goat.app` with Goat closed. Its output,
  `build.noindex/`, is hidden from Spotlight. Don't rebuild over a copy that is running.
  To update, merge the new upstream source and rebuild. Never open Goat and HerdrM at
  once: they would fight over the same terminals.

## Performance

Measured 17/12/2026 against an isolated herdr server (3 spaces, 8 panes, 3 Claude Code
sessions working, shell output generators), with the perf kit in
`~/Documents/Goat-publish/perf` (`README.md` there): an invisible, never-key copy of Goat
built with a probe that reports CPU, main-thread busy time, wakeups, footprint and the cost
of switching panes and spaces. Never point it at the user's server or Goat.

- Anything SwiftUI animates every frame (`TimelineView(.animation)`, `repeatForever`)
  re-renders the window's whole hosting view each frame, and keeps doing so with the window
  hidden: ~3 ms a frame, 8–10 % of the main thread at 30 fps. Continuous motion is Core
  Animation on a layer (`WorkingSpinner`), which costs the app nothing per frame.
  `TimelineView(.periodic)` with a long period (the sidebar's 20 s, the Usage card's
  `.everyMinute`)
  is fine.
- Every view observes the whole `AppModel`, so any published write re-runs every body,
  and every kept-alive terminal's `updateNSView`. Keep those cheap: `GhosttyRuntime`'s
  `applyTheme` / `applyFontSettings` stop at an unchanged call (building the font config
  asks the font manager twice). Write a `@Published` value only when it changes, above
  all inside `onChange` (`InspectorModel.follow`): there each write re-runs the view
  graph at once.
- Launch: about 220 ms from exec to the first frame, warm. Keep the main thread clear
  before it: the orphaned-tunnel reap (`ps` over every process, ~50 ms) runs off it, and
  `SSHTunnel.ensureUp` waits for it before starting a tunnel.
- Output from herdr never reaches the main thread on its own: a Claude pane's
  `thumbnailOutputArrived` hops there only while a pasted image could still be drawn
  (`updateThumbnailSignal`), so panes streaming output in the background cost the app's
  main thread nothing (35 → 3 wake-ups a second).
- Memory: about 40 MB per attached terminal, nearly all Ghostty's IOSurfaces (a swap
  chain at the pane's full size, kept while it's hidden). Terminals aren't limited (the
  user's decision), so footprint grows with every pane opened: ~370 MB with 8.

## Layout

- `Packages/HerdrKit` — SPM library: NDJSON-over-Unix-socket RPC
  (`SocketRPC`), models, `Device`/`DeviceStore` (persisted to
  `~/Library/Application Support/HerdrM/devices.json`). macOS-only files are
  `#if os(macOS)`-gated: `SSHTunnel` (OpenSSH forward), `HerdrService` facade,
  `ShellEnvironment`, `LocalServer`, `SSHCredentialStore`.
- `Sources/HerdrM` — macOS SwiftUI app (XcodeGen `project.yml`). The terminal is
  libghostty (`GhosttyTerminal` product of Lakr233/libghostty-spm, Metal): each
  pane is a host-managed `InMemoryTerminalSession` fed by `TerminalProcess`, a
  local `forkpty` byte pump. `LineBreakTerminalView` subclasses ghostty's
  `AppTerminalView` and keeps herdrm's own behavior (light-mode ANSI adapter,
  ⌘-editing-key readline chords via `session.sendInput`, agent-aware paste).

## Build & test

```sh
make build      # xcodegen + xcodebuild → build/Build/Products/Debug/Goat.app
make run
make kit-test   # HerdrKit integration tests (need a running local herdr)
HERDRM_E2E_SSH_TARGET=user@host make kit-test   # + remote SSH E2E
```

xcodebuild needs `-skipPackagePluginValidation`; the Makefile passes it. Building
against Xcode 27 needs the Metal toolchain component (libghostty compiles a Metal
shader): `xcodebuild -downloadComponent MetalToolchain` once.

**Shell commands an agent runs: never trip Claude Code's safety prompts.** The user
runs agents with bypass permissions, but Claude Code still stops and asks before
some commands it judges dangerous, for example `rm -rf $OUT/*` ("possibly-empty
variable path"). Each stop blocks the run until the user answers. Write such
commands in the safe form: `rm -rf "${OUT:?}"/*`, a literal path, or `mv` to the
scratchpad instead of `rm`.

## Release

None. Upstream's release workflow (notarizing, Sparkle, Homebrew) was removed with the
updater; `git show v0.7.4:AGENTS.md` describes it.

## Reviewing contributions

Read these paths line by line in any PR:
- `.github/workflows/`.
- `project.yml`, `Package.swift`, `Makefile`: new dependencies, build scripts, or signing changes.
- Third-party Actions and downloads in workflows are pinned by commit SHA or checksum; keep them pinned.

## herdr protocol notes (0.9.0, private protocol 22; verified against the live socket)

- Requests are NDJSON `{"id","method","params"}` on `~/.config/herdr/herdr.sock`;
  `params` must be present even when empty (`{}`), or the server rejects the request.
- `tab.create` returns the new pane as `result.root_pane.pane_id`.
- `events.subscribe` takes `{"subscriptions":[{"type":"pane.updated"},…]}`.
  `pane.agent_status_changed` is pane-scoped and must be subscribed with `pane_id`;
  status transitions do not emit `pane.updated`. HerdrM appends one scoped status
  subscription for every known pane and re-subscribes when pane topology changes.
  `pane.scroll_changed` / `pane.output_matched` are scoped too.
- Terminal attach: agents use `herdr agent attach <pane_id> --takeover`; bare shells use
  `herdr terminal attach <terminal_id> --takeover` (takes the pane over from other attached
  clients). Remote devices run it through `ssh -tt` with PATH prepended
  (`sshd` exec is not a login shell; herdr lives in `/opt/homebrew/bin` on macOS hosts).
- Agent status buckets sort Blocked > Done > Working > Idle (matches Heeler).
