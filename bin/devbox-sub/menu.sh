#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=bin/devbox-sub/common.sh
source "$DEVBOX_PATH/bin/devbox-sub/common.sh"

show_header() {
  printf '\n\n'
  cat <<'BANNER'
  ██████╗  ███████╗ ██╗   ██╗██████╗  ██████╗  ██╗  ██╗
  ██╔══██╗ ██╔════╝ ██║   ██║██╔══██╗ ██╔═══██╗╚██╗██╔╝
  ██║  ██║ █████╗   ██║   ██║██████╔╝ ██║   ██║ ╚███╔╝
  ██║  ██║ ██╔══╝   ╚██╗ ██╔╝██╔══██╗ ██║   ██║ ██╔██╗
  ██████╔╝ ███████╗   ╚████╔╝ ██████╔╝ ╚██████╔╝██╔╝ ██╗
  ╚═════╝  ╚══════╝    ╚═══╝  ╚═════╝   ╚═════╝ ╚═╝  ╚═╝
BANNER
  echo "  DevBox — setup and manage your developer server"
  echo
}

usage() {
  cat <<'USAGE'
Usage:
  devbox                  Open the interactive menu
  devbox doctor           Check installation, services, and onboarding (alias: status)
  devbox setup [args]     Run onboarding (devbox-setup)
  devbox startup [mode]   Toggle SSH/login auto-attach (herdr, tmux, on, off, status)
  devbox install [app]    Install components or individual AI CLIs
  devbox remove [app]     Remove components or AI CLIs (add --purge for folders)
  devbox clean [flags]    Reclaim disk space (mise, orphans, backups, logs, apt)
  devbox update           Fetch the latest DevBox and update everything
  devbox help             Explain what each command does and needs from you
USAGE
}

run_sub() {
  local sub="$1" rc
  shift

  case "$sub" in
    doctor|status|setup|startup|install|remove|clean|update|help|-h|--help) ;;
    *) echo "devbox: unknown command '$sub'" >&2; usage >&2; exit 2 ;;
  esac

  case "$sub" in
    -h|--help) sub="help" ;;
    status) sub="doctor" ;;
  esac
  if "$DEVBOX_PATH/bin/devbox-sub/$sub.sh" "$@"; then
    rc=0
  else
    rc=$?
  fi
  if (( rc != 0 )) && ! (( rc == 3 && ${DEVBOX_MENU:-0} == 1 )); then
    echo "devbox: '$sub' exited with an error (code $rc)" >&2
  fi
  return "$rc"
}

if (( $# > 0 )); then
  run_sub "$1" "${@:2}"
  exit $?
fi

require_gum
export DEVBOX_MENU=1

while :; do
  clear
  show_header
  choice="$(gum choose "Doctor" "Setup" "Startup" "Install" "Remove" "Clean" "Update" "Help" "Quit" \
    --height 11 --padding="0 2" --header "DevBox")" || exit 0
  [[ -n $choice ]] || exit 0
  sub="${choice,,}"
  [[ $sub == "quit" ]] && exit 0
  if run_sub "$sub"; then
    rc=0
  else
    rc=$?
  fi
  (( rc == 3 )) && continue
  [[ $sub == "help" ]] && exit 0
  echo
  gum choose "<< Back" --height 2 --header "" --no-show-help --padding="0 2" >/dev/null || true
  if [[ $sub == "update" ]] && (( rc == 0 )); then
    exec "$DEVBOX_PATH/bin/devbox"
  fi
done
