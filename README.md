# dotfiles

My macOS dotfiles. Originally forked from [paulirish/dotfiles](https://github.com/paulirish/dotfiles), now rewritten from scratch for 2026.

## What's in here

- **zsh** config (no plugin managers — just Homebrew-installed plugins)
- **tmux** config (minimal, vim-style navigation)
- **Rex** config (`.config/rex/init.lua`) — tmux's core prefix chords for Rex tabs, panes and sessions; tmux itself stays out of Rex (see [Rex](#rex))
- **vim** config (carried forward)
- **git** config (with [delta](https://github.com/dandavison/delta) for diffs)
- **Homebrew** formulae and casks
- **macOS** defaults (curated, not the 500-line kitchen sink)
- **Finder Quick Actions** (`services/`) — e.g. right-click → Copy Path, Open in Reader
- **Agent reader view** — `prefix R` in tmux or Rex (or the *Open in Reader* Quick Action on copied text) opens Claude Code's or Codex's last reply as a Clearly-style HTML page with a persistent Style panel, highlights and a SwiftRead-style speed reader (`bin/reader-*`; guide: [`docs/reader-view.md`](docs/reader-view.md))
- Shell **aliases**, **exports**, and **functions**

## New machine setup

```bash
# 1. Clone this repo
git clone https://github.com/ajt/dotfiles.git ~/dotfiles
cd ~/dotfiles

# 2. Walk through the setup script (don't run it all at once)
cat setup-a-new-machine.sh  # read it first

# 3. Install Homebrew packages
chmod +x brew.sh brew-cask.sh
./brew.sh
./brew-cask.sh

# 4. Create symlinks
chmod +x symlink-setup.sh
./symlink-setup.sh

# 5. Apply macOS defaults
sh .macos

# 6. If you use Rex: install its skill and session-start hook into Claude Code and Codex
rex skill setup

# 7. Restart terminal
```

## Updating an existing machine

One command:

```bash
dotfiles update            # pull, then run only the steps the pull needs
dotfiles update --dry-run  # show what it would run
dotfiles update --all      # force every step (a machine that missed many pulls)
dotfiles update --since main   # already pulled by hand: act on changes since main
```

`dotfiles update` (`bin/dotfiles-update`) fast-forwards the repo, syncs
submodules, diffs the old and new commit, and runs the matching steps below.
`dotfiles cd` jumps into the repo. Most of the repo is symlinked into
`$HOME`, so for many pulls there is nothing to run at all.

What each kind of change needs (this is what the command decides for you):

| Changed in the pull | What to do |
|---|---|
| `.zshrc`, `.aliases`, `.exports`, `.functions`, `.vimrc`, `.gitconfig` | nothing — open a new shell |
| `.tmux.conf` | `prefix r` (reload), or restart the tmux server |
| `.config/rex/init.lua` | `prefix r` in Rex, or `rex config reload` (the updater runs it when a Rex server is up) |
| `~/.extra` (yours, not in the repo) | open a new shell; restart tmux for `TMUX_NEW_WINDOW_DIR`, or apply `TMUX_SHOW_UTC` as described below |
| a script in `bin/` | nothing — `~/bin` is a link to the directory |
| a new `services/*.workflow` Quick Action | `./symlink-setup.sh` (links it and refreshes the Services menu) |
| `codex/hooks.json` | nothing — it is a link; a new file there needs `./symlink-setup.sh` |
| `claude/settings.example.json` | `./symlink-setup.sh` merges only the missing `claude-tmux-state` hook entries into `~/.claude/settings.json` (nothing else added or removed; jq rewrites the file, so indentation may change) |
| `brew.sh` / `brew-cask.sh` | re-run the script |
| `.macos` | `sh .macos` (the updater runs it; asks for your password once, restarts Finder/Dock) |

`symlink-setup.sh` is idempotent and never prompts: existing links print
`OK`; a real file or directory in the way is moved to
`~/.dotfiles-backup/<timestamp>/` (never deleted) and replaced by the link;
`~/.claude/settings.json` only ever gains the `claude-tmux-state` hook
entries it is missing (previous copy backed up first). `~/.extra`,
`~/.gitconfig.local`, `~/.ssh/config` and `~/.codex/config.toml` are
per-machine and never touched.

## Rex

`.config/rex/init.lua` gives [Rex](https://www.superlogical.com/rex/docs) the
tmux prefix chords for what both have: after `ctrl+b`, `c` `n` `p` `1`–`9` for
tabs, `-` `_` `|` to split, `h` `j` `k` `l` to move, `H` `J` `K` `L` to resize,
`z`, `x`, `r` to reload and `e` to edit. `ctrl+b c` opens new tabs in `$HOME`:
`TMUX_NEW_WINDOW_DIR` in `~/.extra` doesn't reach the Rex server, which the app
starts. `R` opens the focused agent's last reply in the reader and `C-r` what
you copied, as in tmux; for a pane of a session on another host, they copy the
agent's transcript from that host first (`rex cp`). The Mac you are sitting at
runs them, so it is the one that needs an up-to-date checkout of this repo.
`i` stands in for valvonta's issue list (below). The other tmux-only extras
have no Rex version: the worktree notice (`prefix b`) and `prefix y`.

Agent state on the tabs needs no hooks in Rex. Claude Code reports its own
state to Rex (the [Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status.md),
OSC 7501), so `bin/claude-tmux-state` stays tmux-only. Rex marks the tab with
a small dot, marks the session in the picker (`ctrl+b s`), and lists every tab
that needs you in the Activity sidebar (`ctrl+b a`). Subagents and background
shells show as their own entries while they run. macOS notifications, the Dock
badge and sounds for each state are under Settings → Notifications → Program
Activity.

The dot is easy to miss, so `.config/rex/tab-status.lua` also puts a glyph at
the end of the tab's name for the states that need you: 🔐 waiting on a
permission, ❓ waiting on an answer, ❌ error, ✅ done (until you look at the
tab). Working gets none; Rex's animated dots show it. `init.lua` starts it
as a background `rex do --all` script whenever the config loads, because Rex
sends no events to `init.lua` itself. If it stops, glyphs stay as they were
until `prefix r` starts it again.

Bindings for tools that aren't in this repo go in
`~/.config/rex-local/init.lua`, which `init.lua` runs last when the file
exists. It is yours and not tracked here; without it nothing changes.

`ctrl+b i` starts work on an issue. It lists the open issues of every repo
checked out directly in your repos folder (`bin/cwork-issues`): `~/Projects`,
or the path on the first line of `~/.config/cwork/repos-dir`, a per-machine
file kept out of this repo (Rex actions don't see shell variables), newest
first, marking the ones that already have a branch; type to filter. Then
pick a kickoff prompt: none, one from the `cwork` library (`cprompt names`;
add your own with `cprompt new NAME`), or *Write your own…* for a one-off
line. A tab opens in a Rex session named after the repo, without
taking focus, and `cwork` makes the worktree there and starts Claude in it; if
something fails, the tab keeps the error and a shell. A repo with no
`make worktree-add` target gets a plain `git worktree` beside it, in
`<repo>-worktrees/<branch>`, branched from `origin/dev`, or the default
branch when there is no `dev`.

A link clicked in a program that captures the mouse, such as Claude Code in
fullscreen, is opened by that program, on the machine it runs on. In a Rex
pane `.exports` sets `BROWSER` to `bin/rex-browser`, which hands the link to
the Rex app (`rex open`) so it opens in the browser of the machine you are
sitting at, also from a session on another host. That needs Remote Control
turned on in Rex.app (Settings → General); without it the link opens on the
pane's machine, as before.

`open` does the same for files. In a pane of a session on another host,
`open report.pdf` (`.functions`) sends the file to the Mac you are sitting at
with `rex open`, which downloads it there and opens the copy, so edits to it
don't come back. It only does so when the Rex app really is on another
machine; on the app's own Mac, and for directories, flags such as `-a` or
when `rex open` fails, it is the ordinary `open`. `command open` skips it.

tmux doesn't run inside Rex: both use `ctrl+b`, so Rex would take tmux's
prefix. In a Rex pane the shell refuses `tmux`, `tmux new` and `tmux attach`
(and `ta`); `tmux ls` and `tmux kill-server` still work, and `command tmux …`
forces the rest. `cwork` and `cpull` (scripts in `bin/`) open their Claude
session in a new Rex tab instead of a tmux window when run in a Rex pane;
`CWORK_LAUNCH=tmux|rex|here` chooses explicitly.

`rex skill setup` writes its Codex hook through the `~/.codex/hooks.json` link,
so it is in `codex/hooks.json`; its Claude hook goes into the per-machine
`~/.claude/settings.json`, so run `rex skill setup` on each new machine.

## Zsh plugins

Plugins are sourced explicitly in `.zshrc` — no plugin manager.

- **zsh-autosuggestions** — inline command suggestions (Homebrew)
- **zsh-syntax-highlighting** — command syntax coloring (Homebrew)
- **zsh-history-substring-search** — filtered history navigation (Homebrew)
- **[zsh-claude-code-shell](https://github.com/ArielTM/zsh-claude-code-shell)** — type `# natural language` and press Enter to generate a shell command via Claude Code CLI (git submodule in `zsh-plugins/`)

## Key tools

| Old | New |
|---|---|
| `ack` / `ag` | `ripgrep` (`rg`) |
| `find` | `fd` |
| `ls` | `eza` |
| `cat` | `bat` |
| `htop` | `btop` |
| `diff` (git) | `delta` |
| `pip` / `virtualenvwrapper` | `uv` |
| Antigen + oh-my-zsh | Homebrew zsh plugins |
| gpakosz/.tmux (58KB) | ~80 lines of tmux.conf |

## Private stuff

Machine-specific config goes in these files (gitignored):

- `~/.extra` — secret env vars, PATH additions, and per-machine knobs:
  - `export TMUX_NEW_WINDOW_DIR="$HOME/Projects"` — where `prefix c` opens a new tmux window (default: `$HOME`; splits always keep the current pane's directory). tmux reads it when the server starts, so restart tmux after changing it. Use `$HOME`, not a quoted `~`; a directory that does not exist falls back to `$HOME`.
  - `export TMUX_SHOW_UTC=1` — add a UTC date/time section to the tmux status bar. Only `1` enables it; unset or `0` keeps the existing local-only clock. See below for examples and applying changes.

New shells and tmux windows never start inside a Python virtualenv, even when
tmux was launched from one: `.tmux.conf` removes `VIRTUAL_ENV` from the
server's environment and `.zshrc` drops an inherited one. Activate a venv in
the shell that needs it, or use `uv run`. (Only `VIRTUAL_ENV`-style venvs are
covered; conda's `CONDA_PREFIX` is left alone.)
- `~/.gitconfig.local` — git credentials, signing key
- `~/.config/rex-local/init.lua` — Rex bindings for private or per-machine tools (see [Rex](#rex))
- `~/.ssh/config` — SSH hosts

## Optional UTC clock in tmux

UTC is hidden by default. To enable it, add this to your **local** `~/.extra`
(this file is gitignored and is never committed):

```sh
export TMUX_SHOW_UTC=1
```

The clock portion changes from `06:27 | 08 Oct` to two labeled sections, with
UTC shown as bold black text on a blue background:

```text
EDT 08 Oct 06:27 | UTC 08 Oct 10:27
```

There is no separator between the date and time within a timezone. The local
zone label follows the system timezone (including daylight saving), and UTC
has its own date so midnight rollover stays clear:

```text
EDT 08 Oct 21:30 | UTC 09 Oct 01:30
```

After editing `~/.extra`, open a new shell to load it. New tmux servers inherit
the setting. To apply it to an **existing** server without ending any sessions,
run these commands from the new shell:

```sh
tmux set-environment -g TMUX_SHOW_UTC "${TMUX_SHOW_UTC:-0}"
tmux source-file ~/.tmux.conf
```

Set `TMUX_SHOW_UTC=0` in `~/.extra` and repeat those steps to disable it. Merely
reloading `.tmux.conf` does not load changes from `.extra`. The clock uses the
existing 10-second status refresh interval.
