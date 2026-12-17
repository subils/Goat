# Changelog

All notable changes to Goat are documented in this file. The format is based on
[Keep a Changelog](https://keepachangelog.com); versions follow semver.

## [Unreleased]

### Fixed

- **Option types characters by default.** "Use Option as Meta key" now starts off, so layouts that type @, [, ], { and } with Option (Spanish, German) work in the terminal. Turn it on in Settings → Terminal for Meta.
- **The Usage card alone is a narrow strip.** With Tasks and Agents hidden, the right column shrinks to a thin strip as tall as the terminal's card, holding two upright bars, 5h above Week, each filling from the foot (grey, orange from 80 %, red from 95 %) with its label and percentage read upwards and the reset at the top; the exact times are in the tooltip. No title: only a ✕. The terminal gets the room back. When Tasks or Agents come back the strip turns into the usual card on the cards' spring (and back again when they go), the ✕ slides it out through the window's edge, and turning the panel on with Usage alone slides it in; the terminal resizes once each time.
- **A click on a tab selects it when the button comes up**, so pressing a tab to drag it no longer switches to it first.
- **Running subagents no longer show as "Stopped"** in the Agents card when Claude's session file was written before its transcript appeared: the session file is now read again when the transcript is first found, instead of only when the session's status next changed.
- **Split panes are cards of their own**, like the right panel's: rounded corners all round, the same shadow, and the same gap between them, through which the window's glass shows, instead of one dark block with square bottom corners and a thin line between panes. The gap is the handle to resize them, with a grabber on hover. Opening or closing a split (⌘D, a subagent from the Agents card, a pane closed) is animated: the card that stays slides to make room and the new one grows out of its edge, or shrinks back into it as the other takes the room; each terminal resizes once, never during the motion.
- **A subagent opened from the Agents card asks for permission as main does.** It takes main's own permission flags (`--dangerously-skip-permissions`, `--permission-mode`, allowed and disallowed tools, extra folders) instead of opening in the settings' default mode ("auto mode on") beside a main that bypasses permissions.
- **A card's title never breaks over two lines** in a narrow card ("Age / nts" with Tasks and Agents side by side): its short state gives way instead.
- **A long prompt keeps its end and the footer on screen inside Goat.** Claude Code's fullscreen view gives everything under the transcript half the pane but lets the prompt take a third, so its task list or agent rows pushed the line being typed, the prompt's border and the footer below the last row. The goat-panel mod (0.3.1) now also moves the agent rows aside while the prompt needs their room when the panel is off; with the panel on they were already hidden and Claude's own task list is off. Restart Claude sessions started before the mod or with `CLAUDE_CODE_ENABLE_TODO_TOOLS` set.
- **A click on a tab only selects it**: it no longer opens the ⌘K palette, which opens from ⌘K or the new search bar alone.
- **The sidebar button no longer sits on the first tab** when ⌘B hides the sidebar: it drops onto the tab bar's line beside the traffic lights, the tabs make room for it, and it goes back when the sidebar opens, on the same spring as the sidebar.
- **The terminal never runs past its card's bottom edge** when the window shrinks while the cards are still settling.
- **Dropping a pinned tile on a space** unpins it instead of moving the agent.
- A card or a gap dragged when the window lost focus no longer leaves the cards stuck mid-drag; closing a window while Claude's files change can no longer crash Goat.

### Changed

- **Next and previous agent are now ⌥⌘] and ⌥⌘[**, since ⌘] and ⌘[ are Forward and Back.

- **A Usage card** under Tasks and Agents shows your Claude subscription's limits as two pills shaped like the sidebar's rows, "5h limit" and "Week limit": the use fills each from the left in a soft tint (grey, a light orange from 80 %, a light red from 95 %), with the percentage after the label and when it resets at the right ("2h 7m", "2d 4h"; the exact time in the tooltip). New figures slide and roll into place, the reset times change on the minute, and figures not refreshed for ten minutes are dimmed. Like the other cards it can be dragged, folded (its title then shows both figures) and closed per session; stacked, it is only as tall as its two pills. It shows whenever the cards do, even without tasks or agents. The usage meter at the foot of the sidebar is gone.

- **Tasks and Agents look like the sidebar.** Their rows have the sidebar's height, spacing and corners, the task in progress and an open subagent take the sidebar's light selection instead of a blue block, the titles are the sidebar's small grey section titles, and all marks share one size and one spinner. A subagent shows its time, tools and tokens on a quiet second line, and what it is doing only while open.

- **The Agents card lists subagents only.** The "main" row is gone: the ✕ in a subagent's pane, or a second click on its row, goes back to main.

- **A search bar at the top of the sidebar**, above the pinned agents: a click opens the palette. **⌘K now closes the palette too**, as Esc does.

- **A subagent opens in Claude Code itself.** Clicking one in the Agents card splits main's pane and runs Claude Code there on the subagent's conversation (`claude --resume <its transcript> --fork-session`): main's prompt to it and its work, drawn by Claude Code, with a prompt to go on talking to it. Clicking the row again, or the ✕ in the pane's header, closes it. One still working opens as far as it has got and reopens by itself when it finishes. Only looked at, it leaves no session behind; talked to, it is a real session (named after the subagent in `/resume`), and opening the subagent again continues it. Goat's own chat card for subagents is gone.

- **Tasks and Agents show what is going on now.** What is under way comes first (tasks in progress, then to do; agents working), then what finished in the last five minutes, newest first, with its check. Everything that finished earlier folds into one quiet "12 done" row at the foot, with a chevron that opens and shuts it; it starts shut. A finished row slides to its place, and five minutes later slides into "N done" as the count rolls. A card with nothing under way or recent hides by itself. The tasks' progress bar and the agents' blue "Show all finished" link are gone.

- **A small picture preview in Claude Code**: hovering a pasted `[Image #N]` opens the picture just above it, centred on it, at most 320 points and 40 % of the screen high, fading in, instead of a window up to 800 points beside the pointer that covered the screen. It is Goat's fork of midudev's Image Preview (`image-preview@goat`, in `Integrations/claude-code-image-preview`), installed in place of `image-preview@better-claude`; restart Claude sessions to load it.

- **Fewer context menus**: the tab bar's + opens a terminal on a plain click, and New Standalone Terminal is in the File menu. Agent rows close with a ✕ on hover (double-click renames, drag pins), pinned tiles unpin by dragging out, and an imported terminal theme is removed with its ✕ on hover.

- **One way between panes**: the Terminal menu keeps Focus Left / Right / Top / Bottom (⌥⌘ arrows); Next and Previous Pane (⌃⇧ arrows) are gone, so those keys reach the terminal. ⌘K marks an agent that needs you with the orange mark only.

- **A shorter Settings**: two panes, General (theme, interface size, sound) and Terminal (theme, size, Option as Meta). The About pane, the tab-panes switch (still in Terminal › Show Tab Panes, ⇧⌘L), the herdr status symbols option and the explanatory lines are gone.

- **Lighter while agents work.** The sidebar's loaders are turned by Core Animation, so Goat no longer redraws its window 30 times a second while any agent works, nor while its window is hidden. With three Claude sessions working: 8.6 % CPU → 1.2 %, main thread 7.4 % → 0.2 %, 91 → 35 wake-ups a second.
- **Switching agents and spaces does less work**: the terminals no longer rebuild their font settings on every change, and the cards write only what changed. Main-thread time per switch: agents 62 → 57 ms, spaces 55 → 38 ms (8 panes open).
- **Opens a little sooner**: the cleanup of SSH tunnels a crashed Goat left behind no longer holds up the first frame (about 250 → 220 ms from launch to the window drawn).
- **Quieter with agents typing in the background**: Claude panes no longer wake the app on every bit of output just in case a pasted picture needs drawing. Main-thread wake-ups 35 → 3 a second with output streaming in other panes, 60 → 29 with Claude working on screen.

- **A calmer agent list.** One list, most urgent first, without status headers: each agent shows its own name first, its space as a coloured dot, and its state as a small mark at the end; idle agents fold into one row. The header says how many need you.

- **Quieter sounds**: the finished and needs-you chimes play at 40 % of their former volume.

- **New README pictures**: Goat live with real Claude Code fixing a bug, two subagents working and its task list in the cards, on a sky-and-sea desktop with the Lyre icon; light and dark, plus close-ups of the sidebar and the cards.

- **A new icon, Lyre**: an ibex's horns seen head-on, in polished chrome on obsidian. It is a layered Icon Composer icon, so macOS lights the chrome as glass, with a soft reflection under the horns.

- **Grey text is easier to read**: secondary text and the states written in colour keep 4.5:1 contrast on the sidebar, the cards and the bar, in light and dark.

- **The look of the Aster browser**, in light and dark. The terminal sits in a rounded card; the sidebar shows the desktop through the system's material under an even veil; spaces and agents are Aster's rows, with a light pill for the selected one; the tabs are an address bar (one tab is a centred pill with its folder and state, several share the bar as Safari's, and + at the end); ⌘K floats over the window as Aster's palette. At 100 % Goat has Aster's exact proportions; the default 130 % scales them up.

### Added

- **Back and Forward**, beside the sidebar button, as Arc and Dia have them: Back returns to the space, tab and pane you were looking at before, Forward goes there again, as a browser does. Also Go › Back (⌘[) and Forward (⌘]). Quick jumps through agents or ⌘K leave only where you stopped (a place shown for less than a second isn't kept), closed tabs are skipped, and a button with nowhere to go is dimmed. The history lasts while Goat runs. When ⌘B hides the sidebar, the three buttons move together onto the tab bar's line and the tabs make room for them.

- **Drag a tab into a split.** Drag a tab from the bar over the terminal: the pane under the pointer makes room on the side you're nearest (left, right, top or bottom) and a translucent card shows where the tab will go, springing from side to side as you move. Let go and the tab joins the one on screen as a split there, its terminal already running; let go in the middle, back on the bar or outside, or press Esc, and nothing changes. The other way round, drag a pane's header onto the bar to make it a tab of its own where you let go; it gets back the name its tab had.
- **Goat's task list stays current.** Inside Goat the goat-panel mod (0.3.0) gives each background agent Claude launches its own task, in progress until the agent reports (or stops), and reminds Claude once per conversation, unseen, to turn multi-step requests into tasks and never leave one stale. Outside Goat nothing changes.
- **Claude Code leaves its agent rows and usage to Goat.** A Claude Code mod in `Integrations/claude-code-mod` (`goat-panel`) hides the `● main` and subagent rows under Claude's prompt while Goat's panel is on, since the Agents card shows them (⌥⌘I off, Goat closed, or outside Goat, Claude draws them as before). It also writes the 5-hour and weekly usage to `Application Support/HerdrM/claude-usage.json` for Goat, keeps the usage meter out of Claude's footer inside Goat (outside it draws one), and drops the "shift+tab to cycle" and "esc to interrupt" hints. Inside Goat the mod also brings its own task tools (TaskCreate, TaskUpdate, TaskList, TaskGet), which keep the list in the files the Tasks card reads and draw nothing in the terminal, so Claude's checklist above the prompt is gone; Claude's built-in task tools stay off and `CLAUDE_CODE_ENABLE_TODO_TOOLS` is no longer needed. Claude Code offers mods no way to hide the permission-mode label, so it stays.

- **Tasks and Agents appear only when there is something in them.** With no task list and no subagent the terminal has the whole window; a card slides in when Claude makes a task list or starts a subagent, and folds away for a session without them. ✕ hides a card in that session only, until something new turns up.

- **Tasks, agents and their chats beside Claude Code**, as cards like the terminal's: same card, same gap, on the window's material. Tasks shows what Claude still has to do, with the current task highlighted; Agents shows each subagent working, done or interrupted, with its time, tools and tokens, and a click opens its conversation as a chat card that follows it live. Drag a card by its title onto another's side or into its place; the cards always fill the window, the gaps between them resize them, and each scrolls on its own. Fold, close and bring back from the bar; each session keeps its arrangement. ⌥⌘I leaves the terminal alone. Only for agents on this Mac; task lists come from the goat-panel mod's task tools (or Claude's own with `CLAUDE_CODE_ENABLE_TODO_TOOLS=1`).

- **Return waits for Claude to finish.** A message sent from Claude Code's own input while Claude works no longer slips into the running turn: Goat keeps the Return, the text stays in Claude's box as you typed it, and once Claude has answered and gone idle (and you've stopped typing) Goat presses Return for you, so it goes in as a new prompt. Nothing to learn and no buttons: idle, at a question or a permission prompt, with an empty box or a `/` command, Return works as always. A question Claude asks meanwhile is answered with Return as usual (Goat moves your text aside for it and puts it back). Clear the box to drop it; switching or moving the pane keeps it. Goat's prompt queue (the bar icon, its card, the sidebar count and ⌘⏎) is gone. Goat only waits when it is sure Claude is mid-turn (any doubt, or Claude waiting on background agents, and Return goes straight through), and Settings → General → "Wait for Claude's turn on Return" turns it off.

- **Split panes float as cards of their own**, a small gap apart and no line between them. Drag in the gap to share the space; the pane without the keyboard fades.

- **Your Claude usage at the foot of the sidebar**: the 5-hour and weekly limits as two thin bars with their percentage, coloured as they get close; the reset time is in the tooltip. Shown only when a Claude subscription reports it.

- **Two pinned agents** at the top of the sidebar. Drag an agent onto a tile to pin it there, a tile onto the other to swap them, a tile anywhere else in the window to unpin it (Pin is in the agent's menu too); a third pin replaces the oldest.

- **Drag an agent, a tab or a pane to another space** in the sidebar and it moves there still running: its terminal, its subagents, its state and its pin go with it, and if it was the one on screen, you go with it. Drag a tab down out of the bar, or a pane by its header; the space under it lifts to take it.

- **Agents slide to their new group** when their state changes, Working to Needs input for example, with their icon and loader; the count beside each group rolls.

- **Every row, tile and button answers the pointer** as Aster's: a wash on hover, a deeper one while pressed.

- **Your machines at the foot of the sidebar**, as Aster's profiles: this Mac and your servers, one button each, with Settings at the left and + to add a machine. A click on one shows its address and state, and Reconnect, Edit and Remove for a server.

- **Drag spaces to reorder them**, as tabs: the others stand aside, the space settles where you let go, and herdr keeps the order. ⌃1–⌃9 follow it. A click still selects.

- **Spaces and Agents share the sidebar as you like.** Drag the Agents header up or down (a small grabber shows on hover); a double click puts it back at half. Each keeps at least its title and one row, the rest scrolls, and the split is kept as a proportion, so it holds at any window height and interface size.

- **Goat.** The app has its own name, icon, id (`com.gsubils.goat`) and *About* window, which credits HerdrM and Herdr.

- **Interface size.** Sidebar, tabs, headers, sheets and terminals grow together, 80–180 %: ⌘+, ⌘−, ⌘0, or Settings → Appearance. At 100 % it is Aster's proportions; the default is 130 %.

- **A header over each terminal where panes share the window**: the program's icon and name, the folder it is in, following `cd`, and a loader while the agent works. A terminal alone is named by the tab bar's pill. Tabs keep their icon and show the status after the title.

- **JetBrains Mono, bundled**, in Medium as Herdr uses it.

- **Keys for agents and spaces**: ⌘] and ⌘[ go to the next and previous agent in the sidebar's order, ⌃1–⌃9 open a space.

- **Inactive split panes fade**, after Herdr's `veil`, in split tabs.

- **Claude Code's subagents in the sidebar**: the ones at work, each under its agent with a loader. A click opens the agent.

### Fixed

- **No Keychain question at launch**. No secret is read until something needs it.

- **⌘K search closes with a click outside it**, anywhere in the window, or when another app comes forward, as Spotlight does. The click does nothing else: it switches no tab and types nothing in the terminal. New Terminal, the theme picker and the full-message view close the same way; sheets you type into (New Agent, New Space, Add and Edit Device, Rename, SSH sign-in) keep Esc and Cancel only, so nothing typed is lost.

- **"Space · 1 agent"** in search, not "1 agents".

### Changed

- **Loaders turn together.** Every loader of an agent (sidebar, tab, header) is at the same angle, and they draw at 30 frames a second, which looks the same and costs half.

- **No more modal windows.** Errors show in a small banner at the foot of the window that blocks nothing and goes away on its own. The terminal theme picker, the full message and the folder for a new space open in popovers. ⌘T with no space makes one; standalone terminals (outside herdr) are in the + menu of the tabs. Add Device, Edit Device and the SSH password are plain native forms without the icon header. The New Terminal sheet is gone.

- **New spaces as in Herdr.** ⇧⌘N or the + beside Spaces creates one at once, in the open space's folder (or your home folder), named "Space 2" and so on, and opens it with the name ready to edit; Esc or a click elsewhere keeps the name. Right-click the + for another device or "New Space in Folder…", a small popover with the folder browser. The New Space sheet is gone.

- **Renaming happens in place, as in the Finder.** Double-click a space, a tab or an agent's row, or choose Rename from its menu: the name turns into a field with all of it selected. Return keeps it; Esc or a click anywhere else leaves it as it was, and the keyboard goes back to the terminal. The Rename sheets are gone.

- **Hiding the sidebar is smooth.** It slides out and back with the terminal beside it, which is resized once instead of on every frame of the slide (measured: 1 size change instead of about 90, and no frame over 35 ms instead of 82).

- **Tabs move like a browser's.** Dragging one moves the others aside to show where it lands, and on release it settles into its slot instead of jumping. Opening and closing slide the neighbours, and after closing with the mouse the tabs keep their width until the pointer leaves, so the next close button is under it. Switching tabs, by click or shortcut, stays instant, and Reduce Motion turns the sliding off.

- **The title bar is one line.** The traffic lights, the sidebar button and the tabs sit level at every size.

- **Less work while nothing changes.** A herdr update that changes nothing no longer redraws the window, and with the history drawer closed Goat reads the conversation when the agent starts or ends a turn instead of every 3 s.

### Removed

- **Most brand icons.** Claude keeps its creature and Codex its icon; other agents show a terminal. Machines show Apple or Linux.

- **Worktrees grouped under their repository.** Spaces list in herdr's order, each on its own row, and move one at a time.

- **The device filter.** The sidebar always lists every machine's spaces and agents. The machines sit at the bottom of the sidebar, each with its connection dot; right-click one to edit or remove it, and + adds one.

- **Named herdr sessions on other machines.** An SSH device connects to the host's default herdr session. Named sessions on this Mac still show up as their own devices.

- **Terminal font and behaviour settings.** The terminal is JetBrains Mono Medium with copy on select and mouse reporting on, as it was by default. Settings → Terminal keeps the theme, the size, Option as Meta and tab panes. *Import from Ghostty…* is gone too.

- **The local shell beside an agent** (⌃⇧D, ⌃⇧S) and its resize keys. Split the herdr pane with ⌘D or ⇧⌘D instead.

- **Windows machines.** Other machines are reached over SSH when they run macOS or Linux.

- **The ⌃Tab switcher.** Go to agents with ⌘] and ⌘[, spaces with ⌃1–⌃9, anything with ⌘K. ⌃Tab now reaches the program in the terminal.

- **Importing HerdrM's settings.** Goat starts from its own defaults; settings it already copied stay.

- **Files.** The two-pane file manager, its folder button at the right of the tab bar and the code behind it are gone. Drop or paste files onto a terminal to hand them to an agent, on this Mac or over SSH, as before.

- **New Agent.** As in Herdr, an agent starts in a terminal: open one with ⌘T and type `claude`, `codex` or any agent herdr knows, and it joins the sidebar with its icon. The sheet, ⌘N, the + beside Agents, Settings → Agents (launch arguments, YOLO mode, binary paths), the Recent launches and the low-memory warning before a launch are gone.

- **macOS notifications.** Goat no longer posts them or asks for permission at launch; alerts can come from elsewhere, such as Droppy in the notch through a Claude Code hook. The sound when an agent finishes or needs you stays, in Settings → Sound.

- **iPhone access**: the phone app, the relay, its pairing and the *iPhone* settings. This Mac's SSH devices are not affected.

- **Tailcat tunnels.** Other machines are reached over SSH. A tailcat device saved by HerdrM is skipped, and stays in the file the two apps share.

- **HerdrM's sidebar lists** and *Group Sidebar by Space*. Agents are listed by state, spaces above them.

- **Agent Usage**, the opt-in row that ran provider commands to show limits.

- **grazr and plugin actions**: Claude accounts and their sync, the account picker in *New Agent*, and the automatic model switch. Recent launches saved with an account still open, without it.

- **Chinese and the language picker.** The app is in English.

- **Automatic updates.** They would have installed HerdrM over Goat.

- **Machine Stats and the Project panel**. The sidebar no longer samples CPU, RAM and disk, and the titlebar and menus no longer open a project inspector.

## HerdrM 0.7.4 and earlier

Goat starts from HerdrM 0.7.4. Its history is in
[HerdrM's changelog](https://github.com/missuo/herdrm/blob/v0.7.4/CHANGELOG.md).
