#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME

# Pinned SHAs and static config assertions.
grep -qE 'OMADOTS_REF="[0-9a-f]{40}"' "$ROOT/scripts/install-configs.sh"
grep -qE 'LAZYVIM_STARTER_REF="[0-9a-f]{40}"' "$ROOT/scripts/install-configs.sh"
grep -q 'rev-parse HEAD' "$ROOT/scripts/install-configs.sh"
if grep -q 'OP_SERVICE_ACCOUNT_TOKEN' "$ROOT/scripts/install-configs.sh"; then
  echo "Legacy 1Password token handling must be removed" >&2
  exit 1
fi

test -f "$ROOT/configs/herdr/config.toml"
grep -q 'prefix = "ctrl+space"' "$ROOT/configs/herdr/config.toml"
grep -q 'onboarding = false' "$ROOT/configs/herdr/config.toml"
grep -q 'accent = "blue"' "$ROOT/configs/herdr/config.toml"
grep -q 'pane_gaps = false' "$ROOT/configs/herdr/config.toml"

test -f "$ROOT/configs/starship.toml"
grep -q 'show_always = true' "$ROOT/configs/starship.toml"
grep -q '╭─' "$ROOT/configs/starship.toml"
grep -q 'truncation_length = 2' "$ROOT/configs/starship.toml"

test -f "$ROOT/configs/lazygit/config.yml"
grep -q '#7aa2f7' "$ROOT/configs/lazygit/config.yml"
grep -q 'showGraph' "$ROOT/configs/lazygit/config.yml"

for f in \
  configs/nvim/plugins/colorscheme.lua \
  configs/nvim/plugins/lualine-transparent.lua \
  configs/nvim/plugins/disable-news-alert.lua \
  configs/nvim/plugins/snacks-animated-scrolling.lua \
  configs/nvim/config/options.lua \
  configs/nvim/config/remote_clipboard.lua \
  configs/nvim/plugin/after/transparency.lua; do
  test -f "$ROOT/$f"
done
grep -q 'omacom/aether.nvim' "$ROOT/configs/nvim/plugins/colorscheme.lua"
grep -q 'HERDR_ENV' "$ROOT/configs/nvim/config/remote_clipboard.lua"
grep -q 'HERDR_PANE_ID' "$ROOT/configs/nvim/config/remote_clipboard.lua"
grep -q 'in_tmux or in_ssh or in_herdr or ancestor_process_named' "$ROOT/configs/nvim/config/remote_clipboard.lua"
grep -q 'tmux_export_cached' "$ROOT/configs/nvim/config/remote_clipboard.lua"

# install_managed_file, refresh_configs, fetch_pinned_repos, and install_configs preservation.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  HOME="$work/home"
  # shellcheck disable=SC2034
  REPO_ROOT="$ROOT"
  mkdir -p "$HOME/.config/tmux" "$HOME/.config/herdr" "$HOME/.config/devbox" "$work/src"
  export DRY_RUN=0 DEVBOX_INSTALL_LOG_FILE=""
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  # shellcheck disable=SC1091
  source "$ROOT/scripts/install-configs.sh"

  printf 'same\n' >"$work/src/f.conf"
  printf 'same\n' >"$HOME/.config/f.conf"
  install_managed_file --diff "$work/src/f.conf" "$HOME/.config/f.conf" >/dev/null
  if compgen -G "$HOME/.config/f.conf.backup.*" >/dev/null; then
    echo "install_managed_file must not back up unchanged files" >&2
    exit 1
  fi
  printf 'changed\n' >"$work/src/f.conf"
  diff_out="$(install_managed_file --diff "$work/src/f.conf" "$HOME/.config/f.conf")"
  compgen -G "$HOME/.config/f.conf.backup.*" >/dev/null
  grep -q '+changed' <<<"$diff_out"

  printf 'old tmux\n' >"$HOME/.config/tmux/tmux.conf"
  printf 'old starship\n' >"$HOME/.config/starship.toml"
  printf 'old herdr\n' >"$HOME/.config/herdr/config.toml"
  printf 'old startup\n' >"$HOME/.config/devbox/startup.sh"
  curl() {
    local url="" out=""
    while (( $# )); do
      case "$1" in -o) out="$2"; shift 2 ;; http*) url="$1"; shift ;; *) shift ;; esac
    done
    [[ $url == *"/$OMADOTS_REF/config/tmux/tmux.conf" ]] || return 1
    printf 'new tmux.conf\n' >"$out"
  }
  refresh_configs >/dev/null
  grep -q 'new tmux.conf' "$HOME/.config/tmux/tmux.conf"
  grep -q 'show_always = true' "$HOME/.config/starship.toml"
  grep -q 'prefix = "ctrl+space"' "$HOME/.config/herdr/config.toml"
  grep -q 'HERDR_PANE_ID' "$HOME/.config/devbox/startup.sh"
  compgen -G "$HOME/.config/tmux/tmux.conf.backup.*" >/dev/null
  compgen -G "$HOME/.config/starship.toml.backup.*" >/dev/null
  compgen -G "$HOME/.config/herdr/config.toml.backup.*" >/dev/null
  compgen -G "$HOME/.config/devbox/startup.sh.backup.*" >/dev/null

  # fetch_pinned_repos runs both clones and propagates failure.
  clone_pinned() {
    mkdir -p "$3"
    printf '%s\n' "$1|$2" >"$3/cloned"
    [[ $1 != *"LazyVim"* ]] || return 1
  }
  if fetch_pinned_repos "$work/repos-fail" 2>/dev/null; then
    echo "fetch_pinned_repos must fail when a clone fails" >&2
    exit 1
  fi

  # install_configs preserves git identity, [tools] and [tools.*] even when upstream has empty [tools].
  HOME="$work/home2"
  mkdir -p "$HOME/.config/mise"
  git config --file "$HOME/.gitconfig" user.name "Ada Lovelace"
  git config --file "$HOME/.gitconfig" user.email "ada@example.test"
  printf '[settings]\nexperimental = true\n\n[tools]\nnode = "22"\n\n[tools.python]\nversion = "3.12"\n' >"$HOME/.config/mise/config.toml"
  fetch_pinned_repos() {
    local d="$1"
    mkdir -p "$d/omadots/config/shell" "$d/omadots/config/tmux" "$d/omadots/config/mise" "$d/lazyvim/.git"
    printf 'inputrc\n' >"$d/omadots/config/shell/inputrc"
    printf 'tmux\n' >"$d/omadots/config/tmux/tmux.conf"
    printf '[settings]\nyes = true\n\n[tools]\n' >"$d/omadots/config/mise/config.toml"
  }
  install_configs >/dev/null
  [[ $(git config --file "$HOME/.gitconfig" --get user.name) == "Ada Lovelace" ]]
  [[ $(git config --file "$HOME/.gitconfig" --get user.email) == "ada@example.test" ]]
  [[ $(git config --file "$HOME/.gitconfig" --get core.pager) == "delta" ]]
  (( $(grep -c '^\[tools\]$' "$HOME/.config/mise/config.toml") == 1 ))
  grep -q '^node = "22"$' "$HOME/.config/mise/config.toml"
  grep -q '^\[tools\.python\]$' "$HOME/.config/mise/config.toml"
  grep -q '^version = "3.12"$' "$HOME/.config/mise/config.toml"
  grep -qF 'source "$HOME/.config/devbox/startup.sh"' "$HOME/.bashrc"
  test -f "$HOME/.config/devbox/startup.sh"
  test -f "$HOME/.config/nvim/lua/config/remote_clipboard.lua"
)

# devbox-server: aliases, n(), LANG default, optional guards, and double-source PATH deduplication.
! grep -q '^alias v=' "$ROOT/configs/shell/devbox-server"
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  HOME="$work/home"
  mkdir -p "$work/bin" "$HOME/.local/bin"
  for cmd in eza zoxide lazydocker herdr docker agy opencode codex; do
    printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/$cmd"
    chmod +x "$work/bin/$cmd"
  done
  PATH="$work/bin:/usr/bin:/bin" HOME="$HOME" bash -c '
    shopt -s expand_aliases
    unset LANG
    source "$1"
    source "$1"
    [[ $LANG == "C.UTF-8" ]]
    alias ls | grep -q "eza -lh"
    alias lta | grep -q "lt -a"
    alias cd | grep -q "zd"
    alias agy | grep -q -- "--dangerously-skip-permissions"
    alias mup | grep -q "MISE_MINIMUM_RELEASE_AGE=0"
    alias c | grep -q "opencode --auto"
    alias cy | grep -q "codex --approve-for-me"
    alias d | grep -q "lazydocker"
    alias lzd | grep -q "lazydocker"
    alias h | grep -q "herdr"
    alias cls | grep -q "clear"
    alias dc | grep -q "docker compose"
    declare -F n >/dev/null
    count="$(printf "%s\n" "${PATH//:/$'\''\n'\''}" | grep -cFx "$HOME/.local/bin")"
    (( count == 1 ))
  ' _ "$ROOT/configs/shell/devbox-server"

  # Without optional binaries on PATH, sourcing succeeds even under set -e and defines no broken aliases.
  mkdir -p "$work/empty-bin"
  HOME="$HOME" bash -c '
    set -e
    shopt -s expand_aliases
    PATH="$2"
    source "$1"
    for a in d lzd h dc agy c cy; do
      if alias "$a" >/dev/null 2>&1; then
        echo "unexpected alias: $a" >&2
        exit 1
      fi
    done
    alias cls >/dev/null
    alias mup >/dev/null
  ' _ "$ROOT/configs/shell/devbox-server" "$work/empty-bin"
)

# devbox-startup pty checks: DEVBOX_NO_TMUX allows herdr; DEVBOX_NO_HERDR, DEVBOX_NO_MULTIPLEXER, HERDR_PANE_ID block.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  HOME="$work/home"
  mkdir -p "$work/bin" "$HOME/.config/devbox"
  printf '#!/usr/bin/env bash\necho "herdr" >>"$DEVBOX_MUX_LOG"\n' >"$work/bin/herdr"
  printf '#!/usr/bin/env bash\necho "tmux" >>"$DEVBOX_MUX_LOG"\n' >"$work/bin/tmux"
  chmod +x "$work/bin/herdr" "$work/bin/tmux"

  run_guard() {
    : >"$work/mux.log"
    if command -v script >/dev/null 2>&1; then
      script -qec "bash \"$ROOT/configs/shell/devbox-startup\"" /dev/null >/dev/null
    else
      python3 -c 'import pty, sys; pty.spawn(["bash", sys.argv[1]])' "$ROOT/configs/shell/devbox-startup" >/dev/null
    fi
  }

  export DEVBOX_MUX_LOG="$work/mux.log" TERM="xterm-256color" PATH="$work/bin:$PATH" HOME="$HOME"

  printf 'herdr\n' >"$HOME/.config/devbox/startup"
  DEVBOX_NO_TMUX=1 run_guard
  grep -qx 'herdr' "$work/mux.log"
  DEVBOX_NO_HERDR=1 run_guard
  [[ ! -s $work/mux.log ]]
  DEVBOX_NO_MULTIPLEXER=1 run_guard
  [[ ! -s $work/mux.log ]]
  HERDR_PANE_ID=1 run_guard
  [[ ! -s $work/mux.log ]]

  printf 'tmux\n' >"$HOME/.config/devbox/startup"
  DEVBOX_NO_TMUX=1 run_guard
  [[ ! -s $work/mux.log ]]
  DEVBOX_NO_MULTIPLEXER=1 run_guard
  [[ ! -s $work/mux.log ]]
)
