# Changelog

All notable changes to Goat are documented in this file. The format is based on
[Keep a Changelog](https://keepachangelog.com); versions follow semver.

## [Unreleased]

### Added

- **Drag spaces to reorder them**, as tabs: the others stand aside, the space settles where you let go, and herdr keeps the order. ⌃1–⌃9 follow it. A click still selects.

- **Spaces and Agents share the sidebar as you like.** Drag the line between them up or down; a double click puts it back at half. Each keeps at least its title and one row, the rest scrolls, and the split is kept as a proportion, so it holds at any window height and interface size.

- **Goat.** The app has its own name, icon, id (`com.gsubils.goat`) and *About* window, which credits HerdrM and Herdr.

- **Interface size.** Sidebar, tabs, headers, sheets and terminals grow together, 80–180 %: ⌘+, ⌘−, ⌘0, or Settings → Appearance. The default is Herdr's proportions at the size they were used at, 130 %.

- **A header over each terminal**: the program's icon and name, the folder it is in, following `cd`, and a loader while the agent works. Tabs keep their icon and show the status after the title.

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
