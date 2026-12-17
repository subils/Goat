<p align="center">
  <img src="docs/icon.png" width="128" alt="Goat icon: an ibex's horns seen head-on, in chrome on obsidian">
</p>

<h1 align="center">Goat</h1>

<p align="center">
  All your coding agents in one native Mac window.<br>
  <sub>macOS 14+ · Swift · runs on Herdr · free for noncommercial use</sub>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/hero-dark.png">
    <img src="docs/hero.png" width="880" alt="The Goat window on the macOS Sonoma Horizon wallpaper, its glass sidebar showing the hills through it: agents grouped by state, two pinned agents, Claude Code fixing a bug with two subagents working beside a dev server in a split, and its task list, agents and usage in cards on the right">
  </picture>
</p>

Claude Code here, Codex there, a server in another tab. Goat keeps them all in
one place, shows who is working and who needs you, and takes you there in one
click. Each one runs in its real terminal.

## What it does

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/agents-dark.png">
    <img src="docs/agents.png" width="380" alt="The sidebar: one agent needs input, one is working with two subagents under it, two are idle">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/cards-dark.png">
    <img src="docs/cards.png" width="380" alt="The cards beside Claude Code: its task list under way, one task done and the next in progress, its two subagents working, with their time, tools and tokens, and the subscription's usage">
  </picture>
</p>

- **Agents sorted by what they need.** The ones waiting for you first, each with
  its own name, its space and a small state mark; an agent slides to its new place
  as its state changes. Claude Code's subagents appear under the agent that started
  them. Drag the Agents header to give agents or spaces more room.
- **Your Claude usage at a glance.** A Usage card under the others shows the
  5-hour and weekly limits as two pills that fill as you use them, with the
  percentage and when each resets; the fill turns orange, then red, only when a
  limit is nearly used up, and figures that haven't been refreshed for a while
  are dimmed.
- **Move work between spaces by dragging.** Drop an agent, a tab or a pane on
  another space and it moves there without stopping.
- **Two agents always in reach.** Drag an agent onto one of the two tiles at the
  top to pin it; drag the tile away to let it go.
- **Tabs like a browser.** Each space has its own, and you drag them to reorder,
  as you drag spaces in the sidebar.
- **A header on every terminal.** What's running, in which folder, and whether
  it's busy.
- **One size for everything.** ⌘+ and ⌘− scale the whole window, not only the
  text.
- **Agents start in a terminal.** ⌘T opens one at once; type `claude`, `codex` or
  any agent herdr knows and it joins the list. Closing never asks.
- **What Claude is doing, beside it.** Next to a Claude Code session, cards show
  its task list as it ticks off and the subagents it started, with their time and
  tokens, only when there is one or the other, and your Claude usage under them.
  Click a subagent to open it in Claude Code beside the main session. Drag a card by its title
  onto another card's side or into its place; the cards always fill the window, and
  the gaps between them resize them (double-click to even them out). ⌥⌘I leaves
  the terminal alone. Task lists come from the `goat-panel` mod below.
- **No list twice.** With the [`goat-panel`](Integrations/claude-code-mod)
  Claude Code mod, Claude keeps its task list in Goat's Tasks card instead of
  above the prompt (kept current: each background agent gets its own task), hides its own agent rows while the panel is on (and moves them aside when a long prompt needs their room, so the line you type never drops off the bottom), and leaves
  its usage to Goat's Usage card. Install it in Claude Code with
  `/plugin install goat-panel --marketplace subils/Goat` and restart Claude.
- **Pasted pictures at a glance.** The [`image-preview`](Integrations/claude-code-image-preview)
  mod, a fork of midudev's Image Preview, shows a pasted `[Image #N]` in a small
  preview just above it when you hover it. Install `image-preview` from the same
  marketplace in place of `image-preview@better-claude`.
- **Return waits for Claude to finish.** Press Return in Claude Code while it
  works and your message stays in its box until Claude has answered, then goes in
  as a new prompt, instead of slipping into the running turn. No buttons: idle,
  at a question or whenever Goat isn't sure, Return works as always. Off in
  Settings → General.
- **Your agents outlive the window.** Quit Goat and they keep working. Other
  machines join over SSH.


## Install

You need macOS 14 or later, [Xcode](https://apps.apple.com/app/xcode/id497799835)
26 or later, and [Homebrew](https://brew.sh).

```sh
brew install herdr xcodegen
git clone --depth 1 https://github.com/subils/Goat.git
cd Goat
make install
```

That builds Goat, signs it for your Mac, copies it to `/Applications` and opens
it. The first build takes a few minutes. To update, quit Goat and run
`git pull && make install`.

> [!NOTE]
> Closing a tab ends what runs in it, without asking.

## Shortcuts

| Keys | What they do |
|---|---|
| ⌘T · ⇧⌘N | New terminal · space, at once |
| ⌘1–⌘9 | Go to a tab |
| ⌃1–⌃9 | Go to a space |
| ⌘[ · ⌘] | Back · forward, to where you were |
| ⌥⌘] · ⌥⌘[ | Next · previous agent |
| ⌘K | Search everything |
| ⌘D · ⇧⌘D | Split right · down |
| ⌘W | Close the tab |
| ⌘+ · ⌘− · ⌘0 | Bigger · smaller · default size |
| ⌥⌘I | Tasks and agents · terminal alone |

## Credits

Goat is a modified version of **[HerdrM](https://github.com/missuo/herdrm)** 0.7.4
by [missuo](https://github.com/missuo) and its contributors, who built most of what
is here. **[Herdr](https://herdr.dev)** runs the agents underneath, and its own app
inspired this design.

The terminal is [Ghostty](https://ghostty.org), through
[libghostty-spm](https://github.com/Lakr233/libghostty-spm), and the font is
[JetBrains Mono](https://www.jetbrains.com/lp/mono/). The rest is in
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md), and what changed since HerdrM in
[CHANGELOG.md](CHANGELOG.md). HerdrM's own [credits](https://github.com/missuo/herdrm#readme)
apply here too.

Claude, Claude Code and the Claude Code character belong to Anthropic. Goat shows them only
to tell Claude's sessions apart.

Goat isn't affiliated with or endorsed by HerdrM, Herdr, Anthropic or OpenAI.

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md), the same as HerdrM. You can use, change and
share Goat for any noncommercial purpose. You can't sell it or use it commercially.

Goat's changes by **Gsubils** · [gsubils.com](https://gsubils.com)
