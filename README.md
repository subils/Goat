# Goat

A native Mac app for [herdr](https://herdr.dev): your coding agents, their spaces and their
real terminals, in one window.

**Goat is a modified version of [HerdrM](https://github.com/missuo/herdrm) 0.7.4, by
missuo, and its design is inspired by [Herdr](https://herdr.dev).** It is not affiliated
with either. HerdrM's own README, with everything the app does, is at
[missuo/herdrm](https://github.com/missuo/herdrm#readme).

## What is different from HerdrM

- The current space's tabs run along the title bar, and each terminal has a header with its
  program, folder and state.
- The sidebar lists every agent by what it needs: Needs input, Done, Working, Idle. Claude
  Code's working subagents appear under their agent.
- The whole interface scales together, from 80 to 180 % (⌘+, ⌘−, ⌘0).
- JetBrains Mono Medium in the terminal, and split panes fade without the keyboard.
- New Terminal and closing things never ask. ⌘] and ⌘[ go through the agents, ⌃1–⌃9 through
  the spaces.
- No machine stats, no project panel, no automatic updates.

[CHANGELOG.md](CHANGELOG.md) has the details.

## Requirements

macOS 14 or later, and [herdr](https://herdr.dev) 0.9 or later on this Mac and on any
machine you connect to over SSH.

## Build

```sh
brew install xcodegen
make release   # → build.noindex/Build/Products/Release/Goat.app
make kit-test  # HerdrKit tests (needs a running local herdr)
```

## Credits

- [HerdrM](https://github.com/missuo/herdrm), by missuo: the app this one is made from.
- [Herdr](https://herdr.dev): the agent runtime, and the design Goat follows.
- [libghostty-spm](https://github.com/Lakr233/libghostty-spm), by @Lakr233: the Ghostty
  terminal engine.
- [@lbr77](https://github.com/lbr77): the tailcat bridge and the reference for the Ghostty
  terminal ([lbr77/herdrm](https://github.com/lbr77/herdrm)).
- [Heeler](https://github.com/ZingerLittleBee/Heeler) and
  [waku](https://github.com/egoist/waku): HerdrM's transport and sidebar references.
- [JetBrains Mono](https://www.jetbrains.com/lp/mono/) (OFL),
  [iTerm2-Color-Schemes](https://github.com/mbadolato/iTerm2-Color-Schemes),
  [Lobe Icons](https://github.com/lobehub/lobe-icons) and
  [Simple Icons](https://simpleicons.org).

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md), as HerdrM: free to use, modify and share for any
noncommercial purpose.
