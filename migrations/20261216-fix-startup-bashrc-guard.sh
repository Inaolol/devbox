#!/usr/bin/env bash
set -Eeuo pipefail

if [[ -n ${REPO_ROOT:-} && -f $REPO_ROOT/configs/shell/devbox-startup ]]; then
  mkdir -p "$HOME/.config/devbox"
  install -m 0644 "$REPO_ROOT/configs/shell/devbox-startup" "$HOME/.config/devbox/startup.sh"
fi

bashrc="$HOME/.bashrc"
# shellcheck disable=SC2016
source_line='[[ -r $HOME/.config/devbox/startup.sh ]] && source "$HOME/.config/devbox/startup.sh"'

if [[ -f $bashrc ]] && ! grep -q '\.config/devbox/startup\.sh' "$bashrc"; then
  if grep -q 'HERDR_ENV' "$bashrc"; then
    tmp="$(mktemp)"
    awk -v block="$source_line" '
      /^if \[\[ -z \$\{HERDR_ENV:-\}/ {
        print block
        skip=1
        next
      }
      skip && /^fi$/ {
        skip=0
        next
      }
      !skip { print }
    ' "$bashrc" >"$tmp"
    mv "$tmp" "$bashrc"
  else
    printf '\n%s\n' "$source_line" >>"$bashrc"
  fi
fi
