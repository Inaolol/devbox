# DevBox

One command to turn a fresh Debian or Ubuntu server into a terminal workspace, inspired by [Omaterm](https://learn.omacom.io/4/the-omaterm-manual).

## Install

Run as a normal user with `sudo`, not as root:

```bash
curl -fsSL https://raw.githubusercontent.com/Inaolol/devbox/master/bootstrap.sh | bash
```

Works on Ubuntu Server 24.04+ and Debian 12 or 13, on `amd64` and `arm64`. Minimal Debian images need `curl` and `sudo` installed first, and `sudo` still asks for your user password even if you logged in with an SSH key. Open a new login shell when the installer finishes.

## What gets installed

| Area | Tools |
| --- | --- |
| Shell | Bash via [Omadots](https://github.com/omacom-io/omadots), Starship, `fzf`, `eza`, `zoxide`, `bat`, `ripgrep`, `fd` |
| Multiplexer | [Herdr](https://herdr.dev) (`ctrl+space` prefix) and `tmux` |
| Editors and Git | Neovim with LazyVim, Vim, `lazygit`, `delta`, GitHub CLI (`gh`) |
| Docker | Docker Engine, Compose, `buildx`, `lazydocker` |
| AI CLIs | OpenCode, Claude Code, Codex, Antigravity CLI, Pi, Hunk, Node via `mise` |
| System and network | Tailscale, `btop`, `ncdu`, `jq`, `rsync` |

For prompt and multiplexer icons over SSH, set your local terminal to JetBrainsMono Nerd Font.

## Using devbox

Run `devbox` with no arguments for the menu, or run a command directly:

```bash
devbox doctor                # check services, shell setup, onboarding, and state (alias: status)
devbox setup                 # set up Git, GitHub, Tailscale, SSH keys, and login startup
devbox startup [mode]        # switch SSH auto-attach between herdr, tmux, on, off, or status
devbox install [component]   # install ai [tools], docker, tailscale, fonts, node, configs, or all
devbox remove [component]    # remove ai [tools], docker, tailscale, fonts, or node (--purge for folders)
devbox clean [flags]         # reclaim disk space (mise, orphans, backups, logs, apt)
devbox update                # pull the latest release, run migrations, and upgrade APT + mise packages
devbox help                  # show the full command reference
```

You can also run any onboarding step on its own with `devbox setup git`, `github`, `tailscale`, or `ssh --key "ssh-ed25519 AAAA..."`. Password SSH stays on until you add `--disable-password-auth` after confirming key login works. The same command is available as `devbox-setup`.

## SSH login startup

SSH opens a plain Bash shell by default. Launch Herdr anytime with `h`, tmux with `t`, or connect from your laptop with `herdr --remote user@your-server`.

Turn auto-attach on, off, or switch multiplexers anytime:

```bash
devbox startup          # interactive picker
devbox startup herdr    # auto-attach Herdr on login
devbox startup tmux     # auto-attach tmux on login
devbox startup off      # back to a plain shell
devbox startup on       # re-enable your previous multiplexer
devbox startup status   # print the current setting
```

To skip auto-attach for one shell, set `DEVBOX_NO_MULTIPLEXER=1`, `DEVBOX_NO_HERDR=1`, or `DEVBOX_NO_TMUX=1`.

## Shell shortcuts

| Shortcut | Action |
| --- | --- |
| `h` / `t` | Launch or attach to Herdr / tmux |
| `n` | Open Neovim |
| `d` / `lzd` | Open `lazydocker` |
| `dc` | Run `docker compose` |
| `c` / `cx` | Open OpenCode / Claude Code |
| `cy` / `agy` | Open Codex / Antigravity CLI |
| `ic` | Open dev layout with OpenCode |
| `mup` | Update all `mise` tools immediately |
| `g` | Run `git` |
| `ff` | Fuzzy-find files with `bat` preview |
| `ls` / `lta` | List files / git-aware tree via `eza` |
| `cd` | Smart jump via `zoxide`, plus `..` / `...` / `....` |
| `cls` | Clear terminal |

## Install flags and updates

Pass flags to the bootstrap script after `bash -s --`:

```bash
curl -fsSL https://raw.githubusercontent.com/Inaolol/devbox/master/bootstrap.sh |
  bash -s -- --without-ai
```

Flags: `--ai-tools <list|all|none>`, `--without-ai`, `--without-tailscale`, `--without-docker`, `--without-fonts`, `--with-ai`, `--with-tailscale`, `--with-docker`, `--with-fonts`, `--only <base|docker|tailscale|terminal|ai|configs|services>`, `-y`/`--yes`/`--non-interactive`, `--interactive`, and `--dry-run`.

Fresh interactive installs prompt for Docker, Tailscale, which AI CLIs to install (`opencode`, `claude-code`, `codex`, `antigravity-cli`, `pi`, `hunk`), and whether to install JetBrainsMono Nerd Font locally (off by default over SSH). Updates (`devbox update`) never replay prompts.

To debloat later, remove individual CLIs with their folders (`devbox remove codex --purge`), remove whole components (`devbox remove docker --purge`, `devbox remove fonts`), or clean leftover caches, orphan folders, config backups, logs, and APT caches (`devbox clean --dry-run` / `devbox clean --all`).

Run `devbox update` anytime to pull `master`, apply pending migrations, upgrade system APT packages (`apt-get update` and `apt-get upgrade -y`), refresh DevBox's managed configs (`tmux.conf`, `starship.toml`, `herdr/config.toml`, `devbox/startup.sh`), and upgrade all global `mise` tools in one pass (`MISE_MINIMUM_RELEASE_AGE=0 mise upgrade --global --yes`, matching the `mup` shell alias). Setting `MISE_MINIMUM_RELEASE_AGE=0` bypasses `mise`'s release-age cooldown so new releases land immediately — convenient for a personal homelab server, at the trade-off of skipping the cooldown window that helps catch freshly published broken or compromised releases. Updates keep your Git identity, GitHub login, Tailscale state, SSH keys, startup setting, and custom configs. Removed or skipped components stay opted out across updates until you run `devbox install ai`, `devbox install tailscale`, or `devbox install all`.

One note on firewalls: Docker-published container ports bypass UFW, so restrict exposed ports in Docker's `DOCKER-USER` chain.
