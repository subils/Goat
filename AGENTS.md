# herdrm — HerdrM

Native macOS console for [herdr](https://herdr.dev) (the terminal workspace manager for
coding agents). Sidebar lists Spaces (herdr workspaces) and Agents; the bottom-left
footer switches devices (Local + remote herdr hosts over SSH); the right pane is a pure
embedded terminal running `herdr agent attach` — no chat composer.

Design canvas (waku-style sidebar, light/dark): `design/` — published as the
"Herdr for Mac" artifact. `design/canvas.json` notes carry the design tokens and specs.

## Goat, a fork of HerdrM

**Goat** is a modified HerdrM 0.7.4 (tag `v0.7.4` is the untouched upstream source):
`/Applications/Goat.app`, id `com.gsubils.goat`, version 1.0.0. The licence is PolyForm
Noncommercial: keep `LICENSE.md` as it is, and the credit to HerdrM (missuo/herdrm) and
Herdr in the README and in About. Public at
github.com/subils/Goat, a GitHub fork: `main` goes there with a plain `git push`, and
`upstream` is missuo/herdrm. Actions are off there, and there are no releases or tags.

- Only what is seen is called Goat. Code, module, `Packages`, the Application Support
  folder (`HerdrM`) and the Keychain items (`sb.moe.herdrm.*`) keep their names: upstream
  still merges, and devices and passwords need no copying. "Herdrm on iPhone" is the
  author's own app and keeps its name.
- `LegacyDefaults.migrateToGoat` copies the settings of `sb.moe.herdrm` once and leaves
  the originals. Font size 15 and sidebar width 268 were not the user's choice, so they
  are skipped; other values are divided by 1.3, as they are now sizes at 100 %.
- There is no updater: Sparkle, its feed and menu item are out, since upstream's update
  would install HerdrM over this app. Keep them out when merging.
- The icon is `Sources/HerdrM/AppIcon.icon`: a solid #007AFF and one white layer,
  `goat.svg`, made from the drawing the user chose (`Resources/AppIcon/Goat.svg`). Don't
  redesign it.
- **Interface scale** (`InterfaceScale.swift`): every size in a view goes through `ui(_:)`,
  with Herdr's own measures at 100 %. The default, 130 %, is the zoom of the author's Herdr.
  ⌘+ / ⌘− / ⌘0 and Settings → Appearance → *Interface size* change it, 80–180 %. New views
  must use `ui(_:)` too, or they stay small. The terminal's font size is multiplied by it.
- `TitlebarChrome.swift`: the traffic lights move to the line of the tab labels, and
  `TitlebarMetrics.leading` is where content may start beside them.

- `Sources/HerdrM/TabStrip.swift`: Chrome-style tabs of the current space in the title
  bar (click, close, middle-click, rename by double click, drag to reorder), plus the
  standalone shells. ⌘1–⌘9, ⇧⌘[ and ⇧⌘] switch tabs; ⌘W closes the tab.
- `Sources/HerdrM/PaneHeader.swift`: the line over every terminal, after Herdr's own app:
  program icon, name, folder, and at the right end the loader (working), "Needs you"
  (blocked) or a dot (done, unread). It has its own row above the terminal (`headed(by:)`),
  never over it. Tabs, sidebar, pane switcher and headers share `ProgramMark`, and tabs
  keep their icon with the status after the title.
- herdr sends no event on `cd`, so `FolderFollower` asks for the folder (`pane.get`) after
  Return is pressed in a terminal and when another pane is shown; there is no polling. A
  folder changed by anything else shows at the next snapshot or pane switch.
- The accent is the blue of macOS's default buttons, #007AFF (`Theme.accent`), not upstream's
  terracotta. Claude's creature, brand icons and status colours keep theirs.
- Claude's sessions show the Claude Code creature (`ClaudeCreature`), in the sidebar, tabs,
  headers and pane switcher. It is Anthropic's character: the owner of this repository knows
  it and chose to keep it, in the public version too (17/12/2026). Don't swap it for the
  Claude logo, and keep its credit in the README and `THIRD-PARTY-NOTICES.md`.
- Closing tabs, agents and spaces never asks (`AppModel.closeRequest` runs at once).
- `Sources/HerdrM/WorkspaceSidebar.swift`: search, spaces with a colour, agents of every
  space grouped as Needs input / Done / Working / Idle with the time in that state. Times
  are only known from when the app opened. Upstream's lists are still there:
  `defaults write com.gsubils.goat sidebar.classicLists -bool true`.
- The terminal font is JetBrains Mono Medium, as in Herdr. Its TTFs and OFL are in
  `Resources/Fonts`; `registerBundledFonts` registers every bundled TTF. A named family
  takes the chosen weight by style name (`TerminalDefaults.face`) when it has it.
- Menu Go: ⌘] / ⌘[ next and previous agent in the sidebar's order (`selectAgent(offset:)`),
  ⌃1–⌃9 spaces. A ⌃ number with no space has no menu item, so it reaches the terminal.
  On a Spanish keyboard macOS turns ⌘] / ⌘[ into ⌘´ / ⌘ñ, as the menu shows.
- Split panes without the keyboard are `veiled`: the terminal's background at 30 % over
  them (`PaneVeil`). It replaces upstream's whole-pane opacity.
- No Keychain secret is read at launch or on opening Settings: an ad-hoc build is a new
  app to macOS each time, so every read asks. Keep new reads behind what needs them.
- `Sources/HerdrM/Subagents.swift` lists a local Claude Code agent's working subagents
  under it. `ClaudeSubagentReader` (HerdrKit) says which work: not `finished`, not ended
  by "[Request interrupted by user", and written to since the session's process started.
  FSEvents on `~/.claude/projects` triggers it. Read-only, metadata only; subagents of
  workflows (`subagents/workflows/`) carry no end mark, so they are left out.
- ⌘T opens a persistent terminal in the current space, with no dialog.
- Removed at the root, interface and code: Machine Stats (the CPU / RAM / disk line, its
  panel and sampler) and the Project panel (the cube, its probes, classifier and store).
  When merging upstream, keep them out. What stays is the warning that a Linux host has no
  room for another agent: `HostCapacity`, fed by `HostSample`, one short `ssh` read when an
  agent is created. `projects.json` in Application Support, if an older build wrote it, is
  no longer read.
- Small hooks for these in `AppModel`, `ContentView`, `SidebarView` and `HerdrMApp`
  (`git diff v0.7.4`). Upstream's UI tests for the old sidebar lists were not updated.
- Build with `scripts/local-build.sh` from a normal terminal (XcodeGen lives in
  `build-tools/`, ignored by git), then replace `/Applications/Goat.app` with Goat closed. Its output,
  `build.noindex/`, is hidden from Spotlight. Don't rebuild over a copy that is running.
  To update, merge the new upstream source and rebuild. Never open Goat and HerdrM at
  once: they would fight over the same terminals.

## Layout

- `Packages/HerdrKit` — SPM library (macOS + iOS): NDJSON-over-Unix-socket RPC
  (`SocketRPC`), models, `Device`/`DeviceStore` (persisted to
  `~/Library/Application Support/HerdrM/devices.json`). macOS-only files are
  `#if os(macOS)`-gated: `SSHTunnel` (OpenSSH forward), `HerdrService` facade,
  `ShellEnvironment`, `LocalServer`, `DeviceFileService`, `SSHCredentialStore`.
- `Packages/HerdrSSH` — SPM library (iOS 18+): libssh2 + OpenSSL as prebuilt
  arm64 xcframeworks (`Artifacts/PROVENANCE.md`), ported from Heeler's
  HeelerSSH. `SSHConnection` does `direct-streamlocal` to the remote herdr
  socket (one channel per RPC), PTY exec channels for terminal attach.
- `Sources/HerdrM` — macOS SwiftUI app (XcodeGen `project.yml`). The terminal is
  libghostty (`GhosttyTerminal` product of Lakr233/libghostty-spm, Metal): each
  pane is a host-managed `InMemoryTerminalSession` fed by `TerminalProcess`, a
  local `forkpty` byte pump. `LineBreakTerminalView` subclasses ghostty's
  `AppTerminalView` and keeps herdrm's own behavior (light-mode ANSI adapter,
  ⌘-editing-key readline chords via `session.sendInput`, agent-aware paste).
- `Sources/HerdrMobile` — iOS/iPadOS SwiftUI app (`HerdrMobile` target, iOS 18,
  iPhone + iPad). Devices are SSH hosts (Ed25519 device key in Keychain or
  password; TOFU host keys); RPC over `HerdrSSH`; terminal is the same libghostty
  `InMemoryTerminalSession`, fed by the SSH PTY channel, display-first behind an
  APC bootstrap marker + native composer (`agent.prompt`) + key bar
  (`pane.send_input` keys). Macs without a public IP pair by QR code and are
  reached through Herdrm's relay: SSH inside an end-to-end encrypted Noise
  session ([docs/RELAY.md](docs/RELAY.md); the relay server is a private repo).
- `design/` — design canvas working files (`*.dc.html` artboards + `canvas.json`).

## Build & test

```sh
make build      # xcodegen + xcodebuild → build/Build/Products/Debug/Goat.app
make run
make kit-test   # HerdrKit integration tests (need a running local herdr)
HERDRM_E2E_SSH_TARGET=user@host make kit-test   # + remote SSH E2E
make mobile-build  # HerdrMobile + HerdrSSH compile (arm64 Simulator)
make ssh-test      # HerdrSSH Swift Testing on iOS Simulator
```

xcodebuild needs `-skipPackagePluginValidation`; the Makefile passes it. Building
against Xcode 27 needs the Metal toolchain component (libghostty compiles a Metal
shader): `xcodebuild -downloadComponent MetalToolchain` once.

## Contributing

What every PR needs (tests first, all green, CHANGELOG, fake-data demos): [CONTRIBUTING.md](CONTRIBUTING.md).

## Accessibility

UI changes follow [docs/ACCESSIBILITY.md](docs/ACCESSIBILITY.md): every control
has its own VoiceOver name, and click tests go through real hit-testing.

## Release

None. Upstream's release workflow (notarizing, Sparkle, Homebrew) was removed with the
updater; `git show v0.7.4:AGENTS.md` describes it.

## Reviewing contributions

Read these paths line by line in any PR:
- `.github/workflows/`.
- `Packages/HerdrSSH/Artifacts/`: prebuilt binaries. `SHA256SUMS` sits beside them, so a
  PR can change both; `verify-native.sh` checks slices, targets and the
  OpenSSL signature, but only a rebuild from `Sources.lock` proves where a binary came from.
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
