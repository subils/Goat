# Contributing to Goat

Issues and pull requests are welcome.

- A problem that also happens in [HerdrM](https://github.com/missuo/herdrm) is best fixed
  there, so both apps get it.
- Keep a pull request to one change, and say what you saw before and after it.
- Logic in `Packages/HerdrKit` comes with a test. Run `make kit-test`.
- Anything on screen follows [docs/ACCESSIBILITY.md](docs/ACCESSIBILITY.md) and works in
  light and dark. Sizes go through `ui(_:)`, so they follow the interface size.
- Screenshots use made-up names, never real projects, hosts or accounts.
- Add a line to `CHANGELOG.md` under `## [Unreleased]`.

[AGENTS.md](AGENTS.md) explains how the code is laid out. Contributions are shared under
the same terms as the rest of the app, [PolyForm Noncommercial 1.0.0](LICENSE.md).
