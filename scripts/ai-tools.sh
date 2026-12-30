#!/usr/bin/env bash

DEVBOX_AI_TOOLS=(opencode claude-code codex antigravity-cli pi hunk)

canonical_ai_tool() {
  case "${1:-}" in
    opencode) printf 'opencode' ;;
    claude-code|claude) printf 'claude-code' ;;
    codex) printf 'codex' ;;
    antigravity-cli|antigravity|agy) printf 'antigravity-cli' ;;
    pi) printf 'pi' ;;
    hunk) printf 'hunk' ;;
    *) return 1 ;;
  esac
}

ai_tool_label() {
  case "$1" in
    opencode) printf 'OpenCode' ;;
    claude-code) printf 'Claude Code' ;;
    codex) printf 'Codex' ;;
    antigravity-cli) printf 'Antigravity CLI' ;;
    pi) printf 'Pi' ;;
    hunk) printf 'Hunk (git diff TUI)' ;;
    *) return 1 ;;
  esac
}

ai_tool_mise_spec() {
  case "$1" in
    opencode|claude-code|codex|antigravity-cli|pi) printf '%s' "$1" ;;
    hunk) printf 'aqua:modem-dev/hunk' ;;
    *) return 1 ;;
  esac
}

ai_tool_mise_unuse_specs() {
  case "$1" in
    opencode|claude-code|codex|antigravity-cli|pi) printf '%s\n' "$1" ;;
    hunk)
      printf 'aqua:modem-dev/hunk\n'
      printf 'hunk\n'
      ;;
    *) return 1 ;;
  esac
}

ai_tool_binary() {
  case "$1" in
    opencode) printf 'opencode' ;;
    claude-code) printf 'claude' ;;
    codex) printf 'codex' ;;
    antigravity-cli) printf 'agy' ;;
    pi) printf 'pi' ;;
    hunk) printf 'hunk' ;;
    *) return 1 ;;
  esac
}

ai_tool_skill_dirs() {
  case "$1" in
    claude-code) printf '%s\n' "$HOME/.claude/skills" ;;
    codex) printf '%s\n' "$HOME/.codex/skills" ;;
    antigravity-cli) printf '%s\n' "$HOME/.gemini/antigravity-cli/skills" ;;
    pi) printf '%s\n' "$HOME/.pi/agent/skills" ;;
    opencode|hunk) ;;
    *) return 1 ;;
  esac
}

ai_tool_data_paths() {
  case "$1" in
    opencode)
      printf '%s\n' \
        "$HOME/.config/opencode" \
        "$HOME/.local/share/opencode" \
        "$HOME/.local/state/opencode" \
        "$HOME/.cache/opencode" \
        "$HOME/.opencode"
      ;;
    claude-code)
      printf '%s\n' \
        "$HOME/.claude" \
        "$HOME/.claude.json" \
        "$HOME/.claude.json.backup" \
        "$HOME/.config/claude" \
        "$HOME/.local/share/claude" \
        "$HOME/.local/state/claude" \
        "$HOME/.cache/claude"
      ;;
    codex)
      printf '%s\n' \
        "$HOME/.codex" \
        "$HOME/.config/codex" \
        "$HOME/.local/share/codex" \
        "$HOME/.cache/codex"
      ;;
    antigravity-cli)
      printf '%s\n' \
        "$HOME/.gemini/antigravity-cli" \
        "$HOME/.config/antigravity-cli" \
        "$HOME/.local/share/antigravity-cli" \
        "$HOME/.local/state/antigravity-cli" \
        "$HOME/.cache/antigravity-cli"
      ;;
    pi)
      printf '%s\n' \
        "$HOME/.pi" \
        "$HOME/.config/pi" \
        "$HOME/.local/share/pi" \
        "$HOME/.cache/pi"
      ;;
    hunk)
      printf '%s\n' \
        "$HOME/.config/hunk" \
        "$HOME/.local/share/hunk" \
        "$HOME/.local/state/hunk" \
        "$HOME/.cache/hunk"
      ;;
    *) return 1 ;;
  esac
}

mise_config_has_tool() {
  local tool="$1"
  local cfg="${MISE_GLOBAL_CONFIG_FILE:-$HOME/.config/mise/config.toml}"
  [[ -r $cfg ]] || return 1

  local spec
  while IFS= read -r spec; do
    if awk -v target="$spec" -v sq="'" '
      /^\[tools\]/ { p=1; next }
      /^\[/ { p=0 }
      p {
        line = $0
        sub(/^[[:space:]]+/, "", line)
        if (line ~ /^#/ || line == "") next
        eq = index(line, "=")
        if (eq == 0) next
        key = substr(line, 1, eq - 1)
        sub(/[[:space:]]+$/, "", key)
        if ((key ~ /^".*"$/) || (key ~ ("^" sq ".*" sq "$"))) {
          key = substr(key, 2, length(key) - 2)
        }
        if (key == target) { found=1; exit }
      }
      END { exit(found ? 0 : 1) }
    ' "$cfg"; then
      return 0
    fi
  done < <(ai_tool_mise_unuse_specs "$tool")
  return 1
}

ai_tool_installed() {
  local id bin
  id="$(canonical_ai_tool "$1")" || return 1
  bin="$(ai_tool_binary "$id")"
  command -v "$bin" >/dev/null 2>&1 || mise_config_has_tool "$id"
}

default_ai_tools_csv() {
  local joined="" tool
  for tool in "${DEVBOX_AI_TOOLS[@]}"; do
    if [[ -z $joined ]]; then
      joined="$tool"
    else
      joined="${joined},${tool}"
    fi
  done
  printf '%s' "$joined"
}

normalize_ai_tools_csv() {
  local raw="${1:-}"
  raw="${raw#"${raw%%[![:space:]]*}"}"
  raw="${raw%"${raw##*[![:space:]]}"}"

  case "$raw" in
    ""|none)
      return 0
      ;;
    all)
      default_ai_tools_csv
      return 0
      ;;
  esac

  local -a parts=()
  local -A selected=()
  local item id
  IFS=',' read -r -a parts <<<"$raw"
  for item in "${parts[@]}"; do
    item="${item#"${item%%[![:space:]]*}"}"
    item="${item%"${item##*[![:space:]]}"}"
    [[ -n $item ]] || continue
    case "$item" in
      all)
        default_ai_tools_csv
        return 0
        ;;
      none)
        echo "Cannot mix 'none' with other AI tools: $raw" >&2
        return 1
        ;;
    esac
    id="$(canonical_ai_tool "$item")" || return 1
    selected[$id]=1
  done

  local joined="" tool
  for tool in "${DEVBOX_AI_TOOLS[@]}"; do
    if [[ -n ${selected[$tool]:-} ]]; then
      if [[ -z $joined ]]; then
        joined="$tool"
      else
        joined="${joined},${tool}"
      fi
    fi
  done
  printf '%s' "$joined"
}

resolve_effective_ai_tools() {
  local without_ai="${1:-0}" ai_tools_set="${2:-0}" ai_tools_csv="${3:-}"
  if (( without_ai == 1 )); then
    return 0
  fi
  if (( ai_tools_set == 0 )); then
    printf '%s\n' "${DEVBOX_AI_TOOLS[@]}"
    return 0
  fi
  [[ -n $ai_tools_csv ]] || return 0
  local normalized=""
  normalized="$(normalize_ai_tools_csv "$ai_tools_csv")" || return 1
  [[ -n $normalized ]] || return 0
  local -a parts=()
  IFS=',' read -r -a parts <<<"$normalized"
  printf '%s\n' "${parts[@]}"
}

safe_rm_user_path() {
  local path="${1:-}"
  local home_root="${HOME:-}"
  if [[ -z $home_root || $home_root == "/" ]]; then
    echo "Refusing to delete path: unsafe HOME='$home_root'" >&2
    return 1
  fi
  home_root="${home_root%/}"
  if [[ -z $path ]]; then
    echo "Refusing to delete empty path" >&2
    return 1
  fi
  if [[ $path == ".." || $path == ../* || $path == */.. || $path == */../* ]]; then
    echo "Refusing to delete path containing '..': $path" >&2
    return 1
  fi

  local trimmed="${path%/}"
  if [[ -z $trimmed ]]; then
    echo "Refusing to delete '/'" >&2
    return 1
  fi
  if [[ $trimmed != "$home_root/"* ]]; then
    echo "Refusing to delete path outside HOME ($home_root): $path" >&2
    return 1
  fi

  local protected
  for protected in \
    "$home_root" \
    "$home_root/.config" \
    "$home_root/.local" \
    "$home_root/.local/share" \
    "$home_root/.local/state" \
    "$home_root/.cache" \
    "$home_root/.gemini" \
    "$home_root/.ssh"; do
    if [[ $trimmed == "$protected" ]]; then
      echo "Refusing to delete protected directory: $path" >&2
      return 1
    fi
  done

  if (( ${DRY_RUN:-0} == 1 )); then
    printf '[dry-run] would remove %s\n' "$trimmed"
    return 0
  fi
  rm -rf -- "$trimmed"
}

safe_rm_system_path() {
  local path="${1:-}"
  local sys_root="${DEVBOX_SYS_ROOT:-}"
  sys_root="${sys_root%/}"

  local allowed=0 candidate
  for candidate in \
    "${sys_root}/etc/apt/sources.list.d/tailscale.list" \
    "${sys_root}/usr/share/keyrings/tailscale-archive-keyring.gpg" \
    "${sys_root}/var/lib/tailscale" \
    "${sys_root}/etc/apt/sources.list.d/docker.list" \
    "${sys_root}/etc/apt/keyrings/docker.asc" \
    "${sys_root}/etc/docker/daemon.json" \
    "${sys_root}/var/lib/docker" \
    "${sys_root}/var/lib/containerd"; do
    if [[ $path == "$candidate" ]]; then
      allowed=1
      break
    fi
  done

  if (( allowed == 0 )); then
    echo "Refusing to delete non-allowlisted system path: $path" >&2
    return 1
  fi

  [[ -e $path || -L $path ]] || return 0
  if (( ${DRY_RUN:-0} == 1 )); then
    printf '[dry-run] would remove %s\n' "$path"
    return 0
  fi
  sudo rm -rf -- "$path"
}

path_human_size() {
  local path="$1" sz=""
  sz="$(du -sh "$path" 2>/dev/null | awk '{print $1}')" || sz=""
  printf '%s' "${sz:-?}"
}

collect_existing_ai_tool_paths() {
  local id
  id="$(canonical_ai_tool "$1")" || return 1
  local path
  while IFS= read -r path; do
    if [[ -n $path && ( -e $path || -L $path ) ]]; then
      printf '%s\n' "$path"
    fi
  done < <(ai_tool_data_paths "$id")

  if [[ $id == "claude-code" ]]; then
    local -a backups=()
    shopt -s nullglob
    backups=("$HOME"/.claude.json.backup.*)
    shopt -u nullglob
    for path in "${backups[@]}"; do
      if [[ -e $path || -L $path ]]; then
        printf '%s\n' "$path"
      fi
    done
  fi
}

collect_orphan_ai_paths() {
  load_devbox_config
  local -a enabled=()
  local -A active=()
  mapfile -t enabled < <(resolve_effective_ai_tools "$DEVBOX_CFG_WITHOUT_AI" "$DEVBOX_CFG_AI_TOOLS_SET" "$DEVBOX_CFG_AI_TOOLS")

  local tool bin path
  for tool in "${enabled[@]}"; do
    [[ -n $tool ]] && active[$tool]=1
  done

  for tool in "${DEVBOX_AI_TOOLS[@]}"; do
    [[ -n ${active[$tool]:-} ]] && continue
    bin="$(ai_tool_binary "$tool")"
    if command -v "$bin" >/dev/null 2>&1; then
      continue
    fi
    while IFS= read -r path; do
      [[ -n $path ]] && printf '%s\n' "$path"
    done < <(collect_existing_ai_tool_paths "$tool")
  done
}

collect_devbox_backups() {
  local pattern='*.backup.[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]'
  {
    if [[ -d $HOME ]]; then
      find "$HOME" -maxdepth 1 -name "$pattern" -print 2>/dev/null || true
    fi
    if [[ -d $HOME/.config ]]; then
      find "$HOME/.config" -maxdepth 4 -name "$pattern" -print 2>/dev/null || true
    fi
  } | sort -u
}

mise_remove_tools() {
  local mise_bin="$1"
  shift
  (( $# > 0 )) || return 0

  if (( ${DRY_RUN:-0} == 1 )); then
    printf '[dry-run] %s unuse --global --yes %s\n' "$mise_bin" "$*"
    return 0
  fi

  "$mise_bin" unuse --global --yes "$@" || return $?

  local installs_dir="${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/installs"
  if [[ -d $installs_dir ]]; then
    local spec short needs_prune=0
    for spec in "$@"; do
      short="${spec##*/}"
      if [[ -d $installs_dir/$spec || -d $installs_dir/$short ]]; then
        needs_prune=1
        break
      fi
    done
    if (( needs_prune == 1 )); then
      "$mise_bin" prune --yes "$@" 2>/dev/null || true
    fi
  fi
}

purge_ai_tool_paths() {
  local id
  id="$(canonical_ai_tool "$1")" || return 1
  local path
  while IFS= read -r path; do
    [[ -n $path ]] && safe_rm_user_path "$path"
  done < <(collect_existing_ai_tool_paths "$id")

  if [[ $id == "antigravity-cli" ]] && (( ${DRY_RUN:-0} == 0 )) && [[ -d $HOME/.gemini ]]; then
    rmdir "$HOME/.gemini" 2>/dev/null || true
  fi
}
