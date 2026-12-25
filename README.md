<p align="center">
  <img alt="Multiplexer Links: click a file, get it in Neovim" src=".github/assets/banner@2x.png" width="100%">
</p>

<p align="center">
  A small macOS app that opens files in Neovim, in a new tab of the terminal multiplexer you already have open.
  <br>
  It works with <a href="https://www.superlogical.com/rex">Rex</a>, <a href="https://github.com/tmux/tmux">tmux</a> and <a href="https://herdr.dev">Herdr</a>.
</p>

<p align="center">
  <a href="#install">Install</a> · <a href="#write-a-link">Write a link</a> · <a href="#remote-machines">Remote machines</a> · <a href="#safety">Safety</a>
</p>

Terminals can show clickable links, but clicking a file usually opens it in whatever app macOS picks. I wanted it in Neovim, on the right line, next to the shell I was working in. So this app handles `multiplexer-links://` links and does that.

[Visor](https://visor.chadlefort.com) uses it for its Neovim button. Any program that can print a link can use it too.

## Install

```sh
brew install --cask chadlefort/visor/multiplexer-links
```

Or download the zip from the [latest release](https://github.com/ChadLefort/multiplexer-links/releases/latest) and move the app to Applications. It needs macOS 14 or newer, on Apple silicon or Intel. The release is signed with my Apple Developer ID and notarized by Apple.

To build it yourself, you need the Xcode Command Line Tools:

```sh
scripts/install.sh                     # build, install to ~/Applications, register the links
scripts/install.sh --associate-files   # also make it the default app for source files
```

With `--associate-files`, opening a source file from Finder opens it in Neovim too. For Rex, that's a new tab in the session the Rex app shows.

## Settings

Open Multiplexer Links from Applications or Spotlight.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/settings-dark@2x.png">
    <img alt="The settings window: where links open, and which remote hosts they may come from" src=".github/assets/settings-light@2x.png" width="520">
  </picture>
</p>

| Setting          | Links that name no multiplexer, and files from Finder               |
| ---------------- | ------------------------------------------------------------------- |
| Auto             | Open in whichever is running, trying Rex, then tmux, then Herdr      |
| Rex, Herdr, tmux | Open in that one                                                    |
| Off              | Same as Auto. Programs that check the setting write plain file links |

A link that names its multiplexer always opens there.

## Write a link

```text
multiplexer-links://nvim?path=/abs/file.ts&line=42
multiplexer-links://nvim?mux=tmux&path=…&socket=/private/tmp/tmux-501/default&pane=%253
multiplexer-links://nvim?mux=herdr&path=…&workspace=w1&socket=/path/herdr.sock
multiplexer-links://nvim?mux=rex&path=/abs/project/&host=devbox&session=session:…
multiplexer-links://open?path=/abs/README.md
```

To print one in a terminal, wrap it in an OSC 8 hyperlink:

```sh
printf '\e]8;;multiplexer-links://nvim?path=%s&line=42\e\\%s\e]8;;\e\\\n' "$PWD/file.ts" "file.ts:42"
```

| Multiplexer | What an `nvim` link runs                                                              |
| ----------- | ------------------------------------------------------------------------------------- |
| `rex`       | `rex [-S host] window new -s SESSION NAME -c DIR --interactive -- nvim +LINE -- FILE` |
| `herdr`     | `herdr tab create … --focus`, then `herdr pane run PANE 'nvim …'`                     |
| `tmux`      | `tmux [-S socket] new-window -a -t PANE -c DIR -n NAME -- nvim +LINE -- FILE`         |

A `path` can be a directory. The new tab starts there and runs `nvim .`. The app checks that a local path exists. It can't check a remote one, so end a remote directory with `/`.

An `open` link opens a document or an image in its default app. It opens anything else as text.

## Remote machines

A link's `host` is the hostname of the machine that wrote it. Links from this Mac open here. The app refuses links from any other machine until you add it in the settings window, or in `~/.config/multiplexer-links/config.json`:

```json
{
  "multiplexer": "auto",
  "remoteHosts": { "build-server": "devbox" }
}
```

Here, links from `build-server` open through `devbox`. Rex links run `rex -S devbox`, so the name must be a Rex host. Herdr and tmux links run `ssh devbox`.

## Safety

Any app or web page can open a `multiplexer-links://` link, so the app treats every link as untrusted.

- It runs commands as argument lists, never through a local shell, and quotes every argument of a remote command.
- It checks sessions, workspaces and panes, and only uses sockets you own.
- It finds `rex`, `herdr` and `tmux` itself. A link can't name a program.
- It opens scripts, installers and profiles as text, so a link can't start one.
- It only reaches the remote hosts you listed.

Found a way around one of these? Please [report it privately](SECURITY.md).

## Development

```sh
swift build
swift run MultiplexerLinksChecks   # the tests, which need only the Command Line Tools
.build/debug/MultiplexerLinks --url 'multiplexer-links://nvim?mux=rex&path=/tmp/a.md'
swift scripts/make-icon.swift Resources/AppIcon.png
scripts/release.sh                 # build, sign and notarize a release
```

## License

[MIT](LICENSE)
