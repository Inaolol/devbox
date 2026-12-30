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
