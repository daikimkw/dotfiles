# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

This is a **chezmoi**-managed dotfiles repository. The source directory (this repo) is `~/.local/share/chezmoi`, and chezmoi renders/copies files from here into `$HOME`. Files are **not** edited in place at their destination — edit the source here, then apply.

## Core workflow

```sh
chezmoi diff              # preview what would change in $HOME
chezmoi apply -v          # render templates + scripts and write to $HOME
chezmoi apply -v ~/.zshrc # apply a single target
chezmoi edit ~/.zshrc     # edit the source file for a given target
chezmoi cd                # cd into this source directory
chezmoi execute-template < dot_zshrc.tmpl  # test template rendering in isolation
```

Secret scanning (run before pushing; secretlint is the only "lint" here):

```sh
pnpm install                          # first-time: installs secretlint
pnpm exec secretlint "**/*"           # scan repo for leaked secrets
```

## chezmoi naming conventions (critical to understand)

Filenames encode metadata via prefixes; the rendered target name has them stripped:

- `dot_zshrc.tmpl` → `~/.zshrc`, rendered as a Go template.
- `executable_notify.sh` → adds the executable bit.
- `private_config.local` → tightened (0600) permissions.
- `symlink_settings.json.tmpl` → the file's *contents* are a path; chezmoi creates a symlink to it.
- `.tmpl` suffix → processed as a Go text/template with chezmoi's `.chezmoi.*` variables.

When adding a new dotfile, place it here with the correct prefix — do not create it directly in `$HOME`.

## Templating & host targeting

Templates branch on machine identity. The primary personal/work machine is hostname **`daikimkw-pc-1`**; guards like the following gate machine- or OS-specific config:

```
{{ if and (eq .chezmoi.os "darwin") (eq .chezmoi.hostname "daikimkw-pc-1") }}...{{ end }}
```

This pattern appears across `dot_Brewfile.tmpl` (extra casks/CLIs), `dot_zshrc.tmpl` (Homebrew prefix), and the scripts. When adding config, decide whether it is universal or host/OS-scoped and wrap accordingly.

## Scripts (`.chezmoiscripts/`)

chezmoi runs these automatically during `apply`, ordered and gated by filename:

- `run_once_install-homebrew.sh` — runs once per machine; bootstraps Homebrew.
- `run_onchange_after_install-packages.sh.tmpl` — re-runs whenever its rendered content changes. It embeds `{{ include "dot_Brewfile.tmpl" | sha256sum }}`, so **editing the Brewfile changes the hash and retriggers `brew bundle install --no-upgrade`**, which installs missing entries only and never upgrades outdated formulae/casks (upgrading on apply was slow and prompted for sudo). It then runs `code --update-extensions`, which is what actually upgrades already-installed VSCode extensions (`brew bundle` alone only installs missing ones).
- `run_onchange_after_macos-defaults.sh.tmpl` — applies macOS `defaults write` settings.

`run_once_` = execute a single time; `run_onchange_` = re-execute when content changes; `after_` = run after files are written.

## Package management

`dot_Brewfile.tmpl` → `~/.Brewfile` is the single source of truth for Homebrew formulae, casks, Mac App Store apps (`mas "...", id: ...` lines, via the `mas` CLI), and VSCode extensions (`vscode "..."` lines). To add a tool, edit this file; `chezmoi apply` will detect the hash change and run `brew bundle` (install-only).

To upgrade everything manually (apply never upgrades), run `brewup` (a zsh function in `dot_zshrc.tmpl`), which chains:

```sh
brew update                   # refresh Homebrew and formula definitions
brew bundle --global          # install anything in ~/.Brewfile that is missing
brew upgrade --greedy         # upgrade all installed formulae + casks, incl. self-updating ones (Edge, Office, Slack...)
mas upgrade                   # upgrade Mac App Store apps
code --update-extensions      # upgrade VSCode extensions (also done on every apply)
mise upgrade --yes            # newest patch within each line in ~/.config/mise/config.toml
rustup update stable          # rust = "stable" is not upgraded by mise
brew cleanup                  # remove old versions
```

- Language runtimes are managed by mise (`dot_config/mise/config.toml`) with fuzzy versions, never exact pins: `lts` for Node.js, the major for tools, the minor for languages without an LTS (Python, Ruby), and `corretto-17` for Java (projects build Android/Gradle against the global JDK 17). Bump a line by hand when moving to a new minor/major.
- macOS's own `/usr/bin` tools (curl, git, clang, bash, make, rsync, python3) are left as-is rather than duplicated with Homebrew; they update only with macOS/Xcode.
- `brew bundle` has no `--greedy` flag and skips self-updating casks; use `brew upgrade --greedy` for those.
- `brew upgrade` covers everything installed (even entries missing from the Brewfile); `brew bundle` only touches Brewfile entries.
- Some cask upgrades (1password, microsoft-office, ...) prompt for sudo.
- Keep the Brewfile in sync: after a manual `brew install`, add the entry here. Check drift with `brew leaves --installed-on-request` / `brew list --cask` / `mas list` / `code --list-extensions` against the rendered Brewfile.
- Prefer a cask or `mas` entry over a manual download so every app is covered by the upgrade commands above. To bring an app that was installed manually under brew without reinstalling it, add its cask here and run `brew install --cask --adopt <token>`.
- Uninstalling an app that is still listed here (including `mas` entries) makes the next `brew bundle` reinstall it; remove the line first.
- Apps with no cask or App Store listing (e.g. Octoparse) stay manual and rely on their own updaters.

## VSCode config duplication

VSCode settings live in `dot_config/Code/User/` (the XDG-style path). On macOS, the `private_Library/.../Code/User/symlink_*.json.tmpl` files symlink the actual macOS app path (`~/Library/Application Support/Code/User/`) back to `~/.config/Code/User/`, keeping a single canonical copy. Edit the files under `dot_config/Code/User/`.

## Inoreader feeds

`inoreader/*.opml` hold RSS subscriptions. They are not applied to `$HOME` (listed in `.chezmoiignore`); Inoreader's "OPML Subscription" reads them from `https://raw.githubusercontent.com/daikimkw/dotfiles/main/inoreader/<name>.opml` (one subscription per file, each with its own folder: `ai`→AI, `security`→Security, `web`→Web, `web-community`→Web Community).

Inoreader gotchas:

- Sync runs once a day; use the per-row refresh button on `inoreader.com/opml_subscriptions` to apply a push immediately.
- Additions sync automatically, but removals do not, even with "full sync". After deleting a feed from an OPML, also unsubscribe it in Preferences → Content → Feeds.
- The free plan caps subscriptions at 150, and each sync is rejected if `current subscriptions + feeds in that file > 150` (duplicates are not subtracted). Keep `total + largest file <= 150`; split a file when it grows instead of letting it fail.
- Never point two full-sync OPML subscriptions at the same folder; give each file its own folder.
- Before adding a feed, confirm it with `curl -sL --compressed` (some servers always gzip). Feeds behind bot protection (e.g. Vercel's security check) may fail in Inoreader too.

## Conventions

- Write code/config comments in English (see repo memory). User-facing chat is Japanese.
- Work-specific configs must be chezmoi-deployed but git-ignored, never committed/pushed (e.g. `dot_ssh/private_config.local`, `*.pub` — see `.gitignore`).
- `.chezmoiignore` excludes repo-meta files (`README.md`, `package.json`, `node_modules`, etc.) from being applied to `$HOME`.
