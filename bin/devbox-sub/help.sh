#!/usr/bin/env bash
set -Eeuo pipefail

cat <<'HELP'
DevBox help

Run `devbox` to open the interactive menu, or call a command directly:

  devbox doctor           Check installation, services, and onboarding (alias: status)
  devbox setup [args]     Run onboarding (interactive or subcommands)
  devbox startup [mode]   Toggle SSH/login auto-attach (herdr, tmux, on, off, status)
  devbox install [app]    Install tailscale, ai, configs, or all
  devbox remove [app]     Remove tailscale or ai
  devbox update           Fetch the latest DevBox and update everything
  devbox help             This page

------------------------------------------------------------------
Setup (devbox-setup)

Onboarding runs each service and asks what it needs from you:

  git        Needs your name and email. Keeps them in ~/.gitconfig.

  github     Interactive mode opens a browser login via `gh auth login --web`.
             For headless/token auth, pipe a token on stdin:
               devbox-setup github --with-token

  tailscale  Needs nothing from you if run interactively: prints a login
             URL to sign in and enables Tailscale SSH. Unattended setups
             accept an auth key via stdin or flag:
               printf '%s\n' "$TS_KEY" | devbox-setup tailscale --auth-key-stdin [--hostname NAME]
               devbox-setup tailscale --auth-key tskey-... [--hostname NAME]
             If Tailscale is installed but not connected, run:
               sudo tailscale up

  ssh        Needs your SSH public key (ssh-ed25519 AAAA...). It is
             appended to ~/.ssh/authorized_keys for regular OpenSSH
             logins. Add --disable-password-auth to switch to key-only
             authentication once the key is confirmed working.

  startup    Optional SSH/login auto-attach (off by default). Choose
             between plain shell, herdr, or tmux:
               devbox startup [herdr|tmux|on|off|status]
             (Also works as: devbox setup startup ...)

------------------------------------------------------------------
Startup (devbox startup)

By default, SSH/login opens a plain Bash shell. Toggle automatic
multiplexer attachment anytime:

  devbox startup          Open the interactive picker (Off, Herdr, tmux)
  devbox startup herdr    Auto-attach Herdr on new SSH/login shells
  devbox startup tmux     Auto-attach tmux on new SSH/login shells
  devbox startup on       Re-enable the previous mode (or pick herdr/tmux)
  devbox startup off      Disable auto-attach (plain shell)
  devbox startup status   Print the current setting

To skip auto-attach for a single shell when enabled, set:
  DEVBOX_NO_MULTIPLEXER=1, DEVBOX_NO_HERDR=1, or DEVBOX_NO_TMUX=1

------------------------------------------------------------------
Doctor (devbox doctor / devbox status)

Runs a fast, read-only health check across system services (SSH,
Docker, PAM PATH), shell & multiplexer setup, onboarding status, and
DevBox state/pending migrations, and suggests next commands.

------------------------------------------------------------------
Install and remove (devbox install / devbox remove)

  tailscale  Mesh VPN / private tailnet (install or remove).
  ai         AI CLIs via mise: opencode, claude-code, codex,
             antigravity-cli, pi, and hunk (install or remove).
  configs    Re-apply DevBox shell, herdr, tmux, and Neovim configs
             (install only).
  all        Re-runs every default installer including AI and Tailscale
             (install only).

`devbox remove tailscale` and `devbox remove ai` record persistent
opt-outs (`WITHOUT_TAILSCALE=1` / `WITHOUT_AI=1`) in
~/.config/devbox/config so `devbox update` respects your choice until
you re-enable them with `devbox install tailscale`, `devbox install ai`,
or `devbox install all`.

Removing Tailscale cuts this server off your tailnet — if you are
connected over Tailscale SSH, run that removal from the console or
another network.

------------------------------------------------------------------
Update (devbox update)

Fetches the current DevBox release, runs one-time migrations, upgrades
system APT packages (`apt-get update && apt-get upgrade -y`), refreshes
~/.config/tmux/tmux.conf, ~/.config/starship.toml,
~/.config/herdr/config.toml, and ~/.config/devbox/startup.sh, and
upgrades all global mise tools immediately (`MISE_MINIMUM_RELEASE_AGE=0
mise upgrade --global --yes`) while respecting ~/.config/devbox/config
opt-outs. Existing onboarding state (Git identity, GitHub auth,
Tailscale enrollment, SSH keys) is preserved. Run with: devbox update
HELP
