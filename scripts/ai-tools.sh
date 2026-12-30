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

ai_tool_mise_names() {
  case "$1" in
    opencode)
      printf '%s\n' opencode github:anomalyco/opencode npm:@opencode/cli aqua:anomalyco/opencode
      ;;
    claude-code)
      printf '%s\n' claude-code claude aqua:anthropics/claude-code http:claude npm:@anthropic-ai/claude-code
      ;;
    codex)
      printf '%s\n' codex aqua:openai/codex npm:@openai/codex
      ;;
    antigravity-cli)
      printf '%s\n' antigravity-cli agy aqua:google-antigravity/antigravity-cli
      ;;
    pi)
      printf '%s\n' pi aqua:earendil-works/pi github:earendil-works/pi npm:@earendil-works/pi-coding-agent
      ;;
    hunk)
      printf '%s\n' aqua:modem-dev/hunk hunk github:modem-dev/hunk
      ;;
    *) return 1 ;;
  esac
}

ai_tool_mise_unuse_specs() {
  ai_tool_mise_names "$1"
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

_MISE_INVENTORY_LOADED=0
declare -gA _MISE_GLOBAL_INSTALLED=()
declare -gA _MISE_ANY_INSTALLED=()
declare -gA _MISE_CONFIGURED=()

mise_inventory_reset() {
  _MISE_INVENTORY_LOADED=0
  _MISE_GLOBAL_INSTALLED=()
  _MISE_ANY_INSTALLED=()
  _MISE_CONFIGURED=()
}

non_shim_binary_path() {
  local bin="${1:-}" path
  [[ -n $bin ]] || return 1
  while IFS= read -r path; do
    [[ -n $path ]] || continue
    case "$path" in
      */mise/shims/*) continue ;;
    esac
    printf '%s' "$path"
    return 0
  done < <(type -aP "$bin" 2>/dev/null || true)
  return 1
}

mise_inventory_load() {
  if (( _MISE_INVENTORY_LOADED == 1 )); then
    return 0
  fi

  mise_inventory_reset

  local cfg="${MISE_GLOBAL_CONFIG_FILE:-$HOME/.config/mise/config.toml}"
  local key
  if [[ -r $cfg ]]; then
    while IFS= read -r key; do
      [[ -n $key ]] && _MISE_CONFIGURED[$key]=1
    done < <(awk -v sq="'" '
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
        if (key != "") print key
      }
    ' "$cfg")
  fi

  local mise_bin="" tool ver rest
  mise_bin="$(find_mise)"
  if [[ -n $mise_bin && -x $mise_bin ]]; then
    while read -r tool ver rest; do
      [[ -n $tool && -n $ver ]] || continue
      if [[ $ver == *"(missing)"* || $ver == *"(lazy)"* || $rest == *"(missing)"* || $rest == *"(lazy)"* ]]; then
        continue
      fi
      _MISE_GLOBAL_INSTALLED[$tool]="$ver"
    done < <("$mise_bin" -C "$HOME" ls --global --installed --no-header </dev/null 2>/dev/null || true)

    while read -r tool ver rest; do
      [[ -n $tool && -n $ver ]] || continue
      if [[ $ver == *"(missing)"* || $ver == *"(lazy)"* || $rest == *"(missing)"* || $rest == *"(lazy)"* ]]; then
        continue
      fi
      _MISE_ANY_INSTALLED[$tool]="$ver"
    done < <("$mise_bin" -C "$HOME" ls --installed --no-header </dev/null 2>/dev/null || true)
  fi

  _MISE_INVENTORY_LOADED=1
}

mise_tool_global_version() {
  mise_inventory_load
  local name
  for name in "$@"; do
    if [[ -n ${_MISE_GLOBAL_INSTALLED[$name]:-} ]]; then
      printf '%s' "${_MISE_GLOBAL_INSTALLED[$name]}"
      return 0
    fi
  done
  return 1
}

mise_tool_any_version() {
  mise_inventory_load
  local name
  for name in "$@"; do
    if [[ -n ${_MISE_ANY_INSTALLED[$name]:-} ]]; then
      printf '%s' "${_MISE_ANY_INSTALLED[$name]}"
      return 0
    fi
  done
  return 1
}

mise_matching_specs_for_tool() {
  local id
  id="$(canonical_ai_tool "$1")" || return 1
  mise_inventory_load

  local found=0 name
  while IFS= read -r name; do
    [[ -n $name ]] || continue
    if [[ -n ${_MISE_CONFIGURED[$name]:-} || -n ${_MISE_GLOBAL_INSTALLED[$name]:-} || -n ${_MISE_ANY_INSTALLED[$name]:-} ]]; then
      printf '%s\n' "$name"
      found=1
    fi
  done < <(ai_tool_mise_names "$id")

  if (( found == 0 )); then
    ai_tool_mise_spec "$id"
    printf '\n'
  fi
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
  done < <(ai_tool_mise_names "$tool")
  return 1
}

ai_tool_install_state() {
  local id ver="" name
  id="$(canonical_ai_tool "$1")" || return 1
  mise_inventory_load

  local -a names=()
  mapfile -t names < <(ai_tool_mise_names "$id")

  if ver="$(mise_tool_global_version "${names[@]}")"; then
    printf 'installed:%s' "$ver"
    return 0
  fi
  if ver="$(mise_tool_any_version "${names[@]}")"; then
    printf 'unused:%s' "$ver"
    return 0
  fi
  for name in "${names[@]}"; do
    if [[ -n ${_MISE_CONFIGURED[$name]:-} ]]; then
      printf 'missing'
      return 0
    fi
  done
  printf 'none'
}

ai_tool_installed() {
  local state
  state="$(ai_tool_install_state "$1")" || return 1
  case "$state" in
    installed:*) return 0 ;;
    *) return 1 ;;
  esac
}

component_is_installed() {
  local status=""
  case "${1:-}" in
    docker)
      status="$(dpkg-query -W -f='${db:Status-Status}' docker-ce 2>/dev/null || true)"
      [[ $status == "installed" ]]
      ;;
    tailscale)
      status="$(dpkg-query -W -f='${db:Status-Status}' tailscale 2>/dev/null || true)"
      [[ $status == "installed" ]]
      ;;
    fonts)
      compgen -G "$HOME/.local/share/fonts/JetBrainsMonoNerdFont/*.ttf" >/dev/null 2>&1
      ;;
    node)
      mise_tool_global_version node >/dev/null 2>&1
      ;;
    *) return 1 ;;
  esac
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

paths_total_human_size() {
  (( $# > 0 )) || { printf '0B'; return 0; }
  local sz=""
  sz="$(du -sch -- "$@" 2>/dev/null | awk 'END { print $1 }')" || sz=""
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
  mise_inventory_load
  local -a enabled=()
  local -A active=()
  mapfile -t enabled < <(resolve_effective_ai_tools "$DEVBOX_CFG_WITHOUT_AI" "$DEVBOX_CFG_AI_TOOLS_SET" "$DEVBOX_CFG_AI_TOOLS")

  local tool state path
  for tool in "${enabled[@]}"; do
    [[ -n $tool ]] && active[$tool]=1
  done

  for tool in "${DEVBOX_AI_TOOLS[@]}"; do
    [[ -n ${active[$tool]:-} ]] && continue
    state="$(ai_tool_install_state "$tool")"
    case "$state" in
      installed:*|unused:*) continue ;;
    esac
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

  local -A installed_after=()
  local -A seen_rem=()
  local -a remaining=()
  local tool ver rest spec short
  while read -r tool ver rest; do
    [[ -n $tool && -n $ver ]] || continue
    if [[ $ver == *"(missing)"* || $ver == *"(lazy)"* || $rest == *"(missing)"* || $rest == *"(lazy)"* ]]; then
      continue
    fi
    installed_after[$tool]=1
  done < <("$mise_bin" -C "$HOME" ls --installed --no-header </dev/null 2>/dev/null || true)

  local installs_dir="${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/installs"
  for spec in "$@"; do
    short="${spec##*/}"
    if [[ -n ${installed_after[$spec]:-} ]] || { [[ -d $installs_dir ]] && [[ -d $installs_dir/$spec || -d $installs_dir/$short ]]; }; then
      if [[ -z ${seen_rem[$spec]:-} ]]; then
        seen_rem[$spec]=1
        remaining+=("$spec")
      fi
    fi
  done

  if (( ${#remaining[@]} > 0 )); then
    "$mise_bin" uninstall --all --yes "${remaining[@]}" 2>/dev/null ||
      "$mise_bin" prune --yes "${remaining[@]}" 2>/dev/null || true
  fi

  "$mise_bin" reshim 2>/dev/null || true
  mise_inventory_reset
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
