#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME

# Empty migrations directory is a no-op; --dry-run creates no markers; mark_migrations_applied marks without running.
(
  set -e
  REPO_ROOT="$(mktemp -d)"
  HOME="$(mktemp -d)"
  trap 'rm -rf "$REPO_ROOT" "$HOME"' EXIT
  log() { :; }
  run() { (( ${DRY_RUN:-0} == 1 )) && return 0; "$@"; }
  # shellcheck disable=SC1091
  source "$ROOT/scripts/migrations.sh"
  run_migrations
  [[ ! -e $HOME/.local/state/devbox/migrations ]]

  mkdir -p "$REPO_ROOT/migrations"
  cat >"$REPO_ROOT/migrations/20990101-sample.sh" <<EOF
#!/usr/bin/env bash
touch "$REPO_ROOT/executed"
EOF
  chmod +x "$REPO_ROOT/migrations/20990101-sample.sh"

  DRY_RUN=1 run_migrations
  [[ ! -e $HOME/.local/state/devbox/migrations ]]
  [[ ! -e $REPO_ROOT/executed ]]

  DRY_RUN=0 mark_migrations_applied
  [[ -e $HOME/.local/state/devbox/migrations/20990101-sample.sh ]]
  [[ ! -e $REPO_ROOT/executed ]]

  rm -f "$HOME/.local/state/devbox/migrations/20990101-sample.sh"
  run_migrations
  [[ -e $REPO_ROOT/executed ]]
  [[ -e $HOME/.local/state/devbox/migrations/20990101-sample.sh ]]
)

# Earlier migrations (checks and idempotency).
grep -q 'C.UTF-8' "$ROOT/migrations/20260731-set-utf8-locale.sh"
grep -q 'lazygit' "$ROOT/migrations/20260805-install-editor-configs.sh"
grep -q 'colorscheme.lua' "$ROOT/migrations/20260805-install-editor-configs.sh"

(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT

  HOME="$work/aliases"
  mkdir -p "$HOME/.config/shell"
  printf "alias h='herdr'\n" >"$HOME/.config/shell/devbox-server"
  bash "$ROOT/migrations/20261127-devbox-server-aliases.sh"
  bash "$ROOT/migrations/20261127-devbox-server-aliases.sh"
  for pat in "alias lta='lt -a'" "alias cd='zd'" "alias agy=" "alias mup=" "alias c=" "alias cy="; do
    (( $(grep -c "$pat" "$HOME/.config/shell/devbox-server") == 1 ))
  done

  HOME="$work/projects"
  mkdir -p "$HOME/.config/shell"
  touch "$HOME/.config/shell/devbox-server"
  bash "$ROOT/migrations/20261127-projects-and-d-lazydocker.sh"
  bash "$ROOT/migrations/20261127-projects-and-d-lazydocker.sh"
  [[ -d $HOME/projects ]]
  (( $(grep -c "^alias d='lazydocker'$" "$HOME/.config/shell/devbox-server") == 1 ))

  HOME="$work/nvim"
  mkdir -p "$HOME/.config/shell" "$HOME/.config/nvim/lua/plugins"
  printf "alias v='vim'\nalias d='docker'\n" >"$HOME/.config/shell/devbox-server"
  printf '%s\n' '-- old theme' >"$HOME/.config/nvim/lua/plugins/colorscheme.lua"
  REPO_ROOT="$ROOT" bash "$ROOT/migrations/20261127-neovim-laptop-config-and-v.sh"
  grep -q "^alias v='nvim'$" "$HOME/.config/shell/devbox-server"
  grep -q "^alias d='lazydocker'$" "$HOME/.config/shell/devbox-server"
  grep -q 'omacom/aether.nvim' "$HOME/.config/nvim/lua/plugins/colorscheme.lua"
  test -f "$HOME/.config/nvim/lua/config/remote_clipboard.lua"
  compgen -G "$HOME/.config/nvim/lua/plugins/colorscheme.lua.backup.*" >/dev/null

  bash "$ROOT/migrations/20261127-use-n-for-nvim.sh"
  bash "$ROOT/migrations/20261127-use-n-for-nvim.sh"
  ! grep -q "^alias v=" "$HOME/.config/shell/devbox-server"
  (( $(grep -c '^n()' "$HOME/.config/shell/devbox-server") == 1 ))
)

(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT

  HOME="$work/tmux"
  mkdir -p "$HOME"
  touch "$HOME/.bashrc"
  bash "$ROOT/migrations/20260917-auto-attach-tmux.sh"
  bash "$ROOT/migrations/20260917-auto-attach-tmux.sh"
  grep -q 'DEVBOX_NO_TMUX' "$HOME/.bashrc"
  (( $(grep -c 'tmux new-session -s Work' "$HOME/.bashrc") == 1 ))

  HOME="$work/herdr-old"
  mkdir -p "$HOME/.config/shell"
  touch "$HOME/.bashrc" "$HOME/.config/shell/devbox-server"
  bash "$ROOT/migrations/20260917-auto-attach-tmux.sh"
  REPO_ROOT="$ROOT" bash "$ROOT/migrations/20261127-herdr-and-omarchy-defaults.sh"
  [[ $(cat "$HOME/.config/devbox/startup") == "tmux" ]]
  grep -q 'HERDR_ENV' "$HOME/.bashrc"
  grep -q 'prefix = "ctrl+space"' "$HOME/.config/herdr/config.toml"
  printf '# user customized\n' >"$HOME/.config/herdr/config.toml"
  REPO_ROOT="$ROOT" bash "$ROOT/migrations/20261127-herdr-and-omarchy-defaults.sh"
  (( $(grep -c 'HERDR_ENV' "$HOME/.bashrc") == 1 ))
  grep -qx '# user customized' "$HOME/.config/herdr/config.toml"

  HOME="$work/herdr-plain"
  mkdir -p "$HOME"
  printf '# plain\n' >"$HOME/.bashrc"
  REPO_ROOT="$ROOT" bash "$ROOT/migrations/20261127-herdr-and-omarchy-defaults.sh"
  grep -q 'HERDR_ENV' "$HOME/.bashrc"
  [[ ! -e $HOME/.config/devbox/startup ]]
)

# Migration 20261216-fix-startup-bashrc-guard installs startup.sh, replaces inline HERDR_ENV idempotently, preserves startup.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT

  HOME="$work/with-startup"
  mkdir -p "$HOME/.config/devbox"
  printf '# plain\n' >"$HOME/.bashrc"
  REPO_ROOT="$ROOT" bash "$ROOT/migrations/20261127-herdr-and-omarchy-defaults.sh"
  printf 'herdr\n' >"$HOME/.config/devbox/startup"
  REPO_ROOT="$ROOT" bash "$ROOT/migrations/20261216-fix-startup-bashrc-guard.sh"
  test -f "$HOME/.config/devbox/startup.sh"
  grep -q 'HERDR_PANE_ID' "$HOME/.config/devbox/startup.sh"
  grep -qF 'source "$HOME/.config/devbox/startup.sh"' "$HOME/.bashrc"
  ! grep -q 'HERDR_ENV' "$HOME/.bashrc"
  [[ $(cat "$HOME/.config/devbox/startup") == "herdr" ]]
  REPO_ROOT="$ROOT" bash "$ROOT/migrations/20261216-fix-startup-bashrc-guard.sh"
  (( $(grep -c '\.config/devbox/startup\.sh' "$HOME/.bashrc") == 1 ))
  [[ $(cat "$HOME/.config/devbox/startup") == "herdr" ]]

  HOME="$work/no-startup"
  mkdir -p "$HOME"
  printf '# plain\n' >"$HOME/.bashrc"
  REPO_ROOT="$ROOT" bash "$ROOT/migrations/20261216-fix-startup-bashrc-guard.sh"
  REPO_ROOT="$ROOT" bash "$ROOT/migrations/20261216-fix-startup-bashrc-guard.sh"
  test -f "$HOME/.config/devbox/startup.sh"
  (( $(grep -c '\.config/devbox/startup\.sh' "$HOME/.bashrc") == 1 ))
  [[ ! -e $HOME/.config/devbox/startup ]]

  # Migration 20261230-guard-optional-aliases guards exact DevBox aliases and preserves custom ones.
  HOME="$work/alias-guard"
  mkdir -p "$HOME/.config/shell"
  cat >"$HOME/.config/shell/devbox-server" <<'EOF'
alias d='lazydocker'
alias lzd='lazydocker'
alias h='herdr'
alias dc='docker compose'
alias agy='agy --dangerously-skip-permissions'
alias c='opencode --auto'
alias cy='codex --approve-for-me'
alias c='my-custom-opencode'
EOF
  bash "$ROOT/migrations/20261230-guard-optional-aliases.sh"
  bash "$ROOT/migrations/20261230-guard-optional-aliases.sh"
  (( $(grep -c "if command -v opencode >/dev/null 2>&1; then alias c='opencode --auto'; fi" "$HOME/.config/shell/devbox-server") == 1 ))
  grep -qx "alias c='my-custom-opencode'" "$HOME/.config/shell/devbox-server"
  grep -qx "if command -v agy >/dev/null 2>&1; then alias agy='agy --dangerously-skip-permissions'; fi" "$HOME/.config/shell/devbox-server"
  grep -qx "if command -v codex >/dev/null 2>&1; then alias cy='codex --approve-for-me'; fi" "$HOME/.config/shell/devbox-server"
)
