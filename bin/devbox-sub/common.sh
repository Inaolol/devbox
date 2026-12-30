#!/usr/bin/env bash
set -Eeuo pipefail

has_tty() {
  ( : </dev/tty ) 2>/dev/null
}

confirm_action() {
  if [[ -t 0 && -t 1 ]] && command -v gum >/dev/null 2>&1; then
    gum confirm "$1"
  else
    local answer=""
    printf '%s [y/N] ' "$1"
    IFS= read -r answer || return 1
    [[ $answer == [yY] || $answer == [yY][eE][sS] ]]
  fi
}

require_gum() {
  command -v gum >/dev/null 2>&1 && return 0
  echo "This interactive menu needs gum. Use a direct command instead: devbox help" >&2
  return 1
}

exit_back() {
  if (( ${DEVBOX_MENU:-0} == 1 )); then
    exit 3
  fi
  exit 0
}

gum_choose_multi() {
  local __out_var="$1" header="$2"
  shift 2
  local raw="" rc=0
  if raw="$(gum choose --no-limit --height 10 --padding="0 2" \
    --selected-prefix="[✓] " \
    --unselected-prefix="[ ] " \
    --cursor-prefix="[ ] " \
    --header "$header" "$@")"; then
    rc=0
  else
    rc=$?
  fi
  if (( rc != 0 )); then
    exit_back
  fi
  if [[ -z $raw ]]; then
    echo "Nothing selected — press x to select items ([✓]) before pressing Enter." >&2
    return 1
  fi
  printf -v "$__out_var" '%s' "$raw"
}

resolve_devbox_setup() {
  if [[ -n ${DEVBOX_PATH:-} && -x $DEVBOX_PATH/scripts/devbox-setup ]]; then
    printf '%s\n' "$DEVBOX_PATH/scripts/devbox-setup"
  elif command -v devbox-setup >/dev/null 2>&1; then
    command -v devbox-setup
  else
    echo "devbox-setup is not installed. Run the full DevBox installer first." >&2
    return 1
  fi
}
