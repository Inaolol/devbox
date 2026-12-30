#!/usr/bin/env bash
set -Eeuo pipefail

config="$HOME/.config/shell/devbox-server"
[[ -f $config ]] || exit 0

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
changed=0

while IFS= read -r line || [[ -n $line ]]; do
  case "$line" in
    "alias d='lazydocker'")
      line="if command -v lazydocker >/dev/null 2>&1; then alias d='lazydocker'; fi"
      changed=1
      ;;
    "alias lzd='lazydocker'")
      line="if command -v lazydocker >/dev/null 2>&1; then alias lzd='lazydocker'; fi"
      changed=1
      ;;
    "alias h='herdr'")
      line="if command -v herdr >/dev/null 2>&1; then alias h='herdr'; fi"
      changed=1
      ;;
    "alias dc='docker compose'")
      line="if command -v docker >/dev/null 2>&1; then alias dc='docker compose'; fi"
      changed=1
      ;;
    "alias agy='agy --dangerously-skip-permissions'")
      line="if command -v agy >/dev/null 2>&1; then alias agy='agy --dangerously-skip-permissions'; fi"
      changed=1
      ;;
    "alias c='opencode --auto'")
      line="if command -v opencode >/dev/null 2>&1; then alias c='opencode --auto'; fi"
      changed=1
      ;;
    "alias cy='codex --approve-for-me'")
      line="if command -v codex >/dev/null 2>&1; then alias cy='codex --approve-for-me'; fi"
      changed=1
      ;;
  esac
  printf '%s\n' "$line" >>"$tmp"
done <"$config"

if (( changed == 1 )); then
  mv -f "$tmp" "$config"
fi
