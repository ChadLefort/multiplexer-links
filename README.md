# Multiplexer Links

A small macOS app that opens `multiplexer-links://` URLs in your terminal
multiplexer. Click an "Open in Neovim" link in a terminal and the file opens in
Neovim in a new tab of the Rex session, Herdr workspace or tmux session the link
came from. File and image links open with their default macOS app.

Pi's Pretty extension writes these links as OSC 8 hyperlinks.

## Settings

Open Multiplexer Links from Finder or Spotlight to choose where links open and which
remote hosts links may come from. Pi's Pretty extension shares the same setting, so a
change in either place shows up in the other.

| Setting | Pi links | Files from Finder |
| --- | --- | --- |
| Auto | the multiplexer Pi runs in | whichever is running: Rex, then tmux, then Herdr |
| Rex, Herdr, tmux | that multiplexer | that multiplexer |
| Off | plain `file://` links | whichever is running |

## Install

Requires the Xcode Command Line Tools.

```sh
scripts/install.sh                     # build, install to ~/Applications, register the URL scheme
scripts/install.sh --associate-files   # also make it the default app for source files
```

With `--associate-files`, opening a source file from Finder opens it in Neovim in
the default multiplexer. For Rex, that's a new tab in the session the Rex app has open.

## Links

```text
multiplexer-links://nvim?mux=rex&path=/abs/file.ts&line=42&host=mac&session=session:…
multiplexer-links://nvim?mux=herdr&path=…&workspace=w1&socket=/path/herdr.sock
multiplexer-links://nvim?mux=tmux&path=…&socket=/private/tmp/tmux-501/default&pane=%253
multiplexer-links://nvim?mux=rex&path=/abs/project/&host=devbox&session=session:…
multiplexer-links://open?path=/abs/README.md
multiplexer-links://image?path=/abs/screenshot.png&host=devbox
```

| Multiplexer | What a Neovim link runs |
| --- | --- |
| `rex` | `rex [-S host] window new -s SESSION NAME -c DIR --interactive -- nvim +LINE -- FILE` |
| `herdr` | `herdr tab create … --focus`, then `herdr pane run PANE 'nvim …'` |
| `tmux` | `tmux [-S socket] new-window -a -t PANE -c DIR -n NAME -- nvim +LINE -- FILE` |

A Neovim link's `path` may name a directory. The new tab starts in that directory,
takes its name and runs `nvim .` there, and `line` is ignored. Remote paths aren't
checked, so a remote directory needs a trailing `/`. Local paths are checked, and a
trailing `/` there must name a directory.

Without `mux`, links open where files from Finder would.

## Config

`~/.config/multiplexer-links/config.json`, which the settings window edits:

```json
{
  "multiplexer": "auto",
  "remoteHosts": { "build-server": "devbox" }
}
```

A link's `host` is the hostname of the machine that wrote it. Links from this Mac
open locally. Links from other machines are refused unless `remoteHosts` maps that
hostname to a target. Rex links run through `rex -S TARGET`, so the target must be
a Rex host label. Herdr and tmux links, and remote file copies, run through
`ssh TARGET`.

## Safety

Any app or web page can open a `multiplexer-links://` URL, so the app:

- Runs commands as argument lists, never through a local shell. Remote commands
  quote every argument.
- Validates sessions, workspaces and panes, and uses only sockets you own.
- Finds rex, herdr and tmux itself, and never takes a program path from the URL.
- Only reaches remote hosts listed in `remoteHosts`.

## Development

```sh
swift build
swift run MultiplexerLinksChecks   # Command Line Tools lack XCTest and Swift Testing macros
swift scripts/make-icon.swift Resources/AppIcon.png
.build/debug/MultiplexerLinks --url 'multiplexer-links://nvim?mux=rex&path=/tmp/a.md'
```
