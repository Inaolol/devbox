# Style

- Two spaces for indentation, no tabs.
- Bash 5 scripts: `#!/usr/bin/env bash`, `set -Eeuo pipefail` (except user-facing files under `configs/`), `[[ ]]` for string/file tests (unquoted variables, quoted literals), `(( ))` for numeric tests.
- Scripts under `scripts/*.sh` are sourced by `install.sh` — never call `exit` except when intentionally aborting the whole installer.
- Only add comments when explaining a non-obvious decision.

# Update semantics

Updates (`DEVBOX_UPDATE=1`) must never destroy user state:

- Onboarding (Git identity, GitHub auth, Tailscale enrollment, SSH keys) is first-install only and never replayed on update.
- `refresh_configs` only refreshes `~/.config/tmux/tmux.conf`, `~/.config/starship.toml`, `~/.config/herdr/config.toml`, and `~/.config/devbox/startup.sh` (with timestamped backups and diffs when changed). Everything else stays user-owned.
- `~/.config/devbox/config` persists `WITHOUT_AI`, `WITHOUT_TAILSCALE`, `WITHOUT_DOCKER`, `WITHOUT_FONTS`, and `AI_TOOLS` opt-outs/selections across `devbox update`, `devbox remove`, and `devbox install`.
- `devbox doctor` (`devbox status`) is read-only and never modifies system or user state.
- `install_configs` (`--only configs`) preserves Git identity and `~/.config/mise/config.toml` `[tools]`.
- Keep auth state and secrets outside omadots-managed files (`~/.config/gh/hosts.yml`, `/var/lib/tailscale`, `~/.ssh/`).
- Changes that must reach existing installs go in a one-time `migrations/<timestamp>-<name>.sh` script, not by re-running the first-install path.

# Testing & Git

- Run `bash tests/test.sh` after changes and add behavioral tests for new features; exercise new CLI subcommands/scripts via dry-run and a sandboxed `HOME`.
- Run `shellcheck` on changed scripts when available (pre-existing SC1090/SC1091 in `configs/shell/devbox-server` are acceptable).
- Atomic commits using `feat:`, `fix:`, `chore:` prefixes with a lowercase subject. Push uses the `gh` credential helper (`gh auth setup-git`).
