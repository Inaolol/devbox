#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=bin/devbox-sub/common.sh
source "$DEVBOX_PATH/bin/devbox-sub/common.sh"

usage() {
  cat <<'USAGE'
Usage: devbox install [component]

Components: tailscale, ai, configs, all
USAGE
}

app="${1:-}"
case "$app" in
  -h|--help|help) usage; exit 0 ;;
esac

if [[ -z $app ]]; then
  require_gum
  choice="$(gum choose \
    "Tailscale      Mesh VPN / private tailnet" \
    "AI CLIs        OpenCode, Claude Code, Codex, Antigravity, Pi, Hunk" \
    "Configs        Re-apply DevBox shell, herdr, tmux, and Neovim configs" \
    "> All          Re-run every default installer" \
    "<< Back        " \
    --height 8 --header "Install components")" || exit 0

  case "$choice" in
    ""|"<< Back"*) exit 0 ;;
    "> All"*) app="all" ;;
    "Tailscale"*) app="tailscale" ;;
    "AI CLIs"*) app="ai" ;;
    "Configs"*) app="configs" ;;
  esac
fi

case "$app" in
  tailscale)
    "$DEVBOX_PATH/install.sh" --only tailscale
    ;;
  ai)
    "$DEVBOX_PATH/install.sh" --only ai
    ;;
  configs)
    "$DEVBOX_PATH/install.sh" --only configs
    ;;
  all)
    "$DEVBOX_PATH/install.sh" --with-ai --with-tailscale
    ;;
  *)
    echo "devbox install: unknown component '$app'" >&2
    echo "Try: tailscale, ai, configs, all" >&2
    exit 2
    ;;
esac
