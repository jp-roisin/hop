# hop

A tiny ⌘Space launcher for macOS. One Swift file, no Xcode project, themed with
[ayu](https://github.com/ayu-theme) mirage / light following the system appearance.

<p align="center">
  <img src="docs/dark.png" width="49%" alt="hop, ayu mirage">
  <img src="docs/light.png" width="49%" alt="hop, ayu light">
</p>

## What it does

- **Apps** – type a name, `code` finds Visual Studio Code
- **Bookmarks** – keyword → URL, from `~/.config/hop/bookmarks.json`
- **System Settings** – `display`, `sound`, `wifi`, …
- **Commands** – `lock`, `sleep`, `restart`, `shutdown`, `logout`, `empty trash`, `theme`
- **Files** – start with a space: ` resume`
- **Math** – `(12+3)*4^2` shows the result, `⏎` copies it

`↑↓` move · `⏎` open · `⌘⏎` reveal in Finder · `⌘1-9` open row · `esc` close

## Config

```json
[{ "keyword": "linear", "title": "Open Linear", "url": "https://linear.app" }]
```

Icons live in `~/.config/hop/icons/<keyword>.png` (globe otherwise). Both are re-read on every open.

## Install (nix-darwin)

```nix
inputs.hop.url = "github:jp-roisin/hop";

launchd.user.agents.hop.serviceConfig = {
  ProgramArguments = [ "${hop.packages.aarch64-darwin.default}/bin/hop" ];
  RunAtLoad = true;
  KeepAlive = true;
};
```

Free ⌘Space first (Spotlight shortcut / Alfred).

## Develop

```sh
make check                                   # build + self-test
HOP_SNAPSHOT=out.png .build/release/hop --show "sys"   # render a screenshot
```
