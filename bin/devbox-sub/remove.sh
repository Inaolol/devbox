#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=bin/devbox-sub/common.sh
source "$DEVBOX_PATH/bin/devbox-sub/common.sh"
# shellcheck source=scripts/lib.sh
source "$DEVBOX_PATH/scripts/lib.sh"

usage() {
  cat <<'USAGE'
Usage: devbox remove [component]

Components: tailscale, ai
USAGE
}

app="${1:-}"
case "$app" in
  -h|--help|help) usage; exit 0 ;;
esac

if [[ -z $app ]]; then
  require_gum
  choice="$(gum choose \
    "Tailscale      Remove Tailscale from this server" \
    "AI CLIs        Remove AI CLIs and opt out on updates" \
    "<< Back        " \
    --height 5 --header "Remove optional components")" || exit 0

  case "$choice" in
    ""|"<< Back"*) exit 0 ;;
    "Tailscale"*) app="tailscale" ;;
    "AI CLIs"*) app="ai" ;;
  esac
fi

case "$app" in
  tailscale)
    echo "Removing Tailscale cuts this server off your tailnet."
    echo "If you are connected over Tailscale SSH, run this from the console or another network."
    confirm_action "Continue removing Tailscale?" || exit 0
    sudo tailscale down 2>/dev/null || true
    sudo systemctl disable tailscaled 2>/dev/null || true
    ts_status="$(dpkg-query -W -f='${db:Status-Status}' tailscale 2>/dev/null || true)"
    if [[ -n $ts_status && $ts_status != "not-installed" ]]; then
      sudo apt-get purge -y tailscale
    fi
    set_devbox_config_flag WITHOUT_TAILSCALE 1
    echo "Tailscale removed (WITHOUT_TAILSCALE=1 saved to $DEVBOX_CONFIG_FILE)."
    ;;
  ai)
    echo "This removes DevBox AI CLIs (pi, opencode, claude-code, codex, antigravity-cli, hunk) and opts out of AI tools on future updates (node stays installed)."
    confirm_action "Continue removing AI CLI tools?" || exit 0
    mise_bin="$(find_mise)"
    if [[ -n $mise_bin ]]; then
      "$mise_bin" unuse --global pi opencode claude-code codex antigravity-cli aqua:modem-dev/hunk
    fi
    set_devbox_config_flag WITHOUT_AI 1
    echo "AI CLI tools removed (WITHOUT_AI=1 saved to $DEVBOX_CONFIG_FILE)."
    ;;
  *)
    echo "devbox remove: unknown component '$app'" >&2
    echo "Try: tailscale, ai" >&2
    exit 2
    ;;
esac
