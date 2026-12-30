#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=bin/devbox-sub/common.sh
source "$DEVBOX_PATH/bin/devbox-sub/common.sh"
# shellcheck source=scripts/lib.sh
source "$DEVBOX_PATH/scripts/lib.sh"

usage() {
  cat <<'USAGE'
Usage: devbox remove [options] [component|ai-tool ...]

Components:
  ai                    Remove all DevBox AI CLIs and opt out on updates
  docker                Remove Docker Engine, Compose, APT repo, and opt out
  tailscale             Remove Tailscale, APT repo, and opt out
  fonts                 Remove JetBrainsMono Nerd Font and opt out
  node                  Remove global mise Node.js

AI CLIs (one or more, aliases accepted):
  opencode, claude-code (claude), codex, antigravity-cli (agy), pi, hunk

Options:
  --purge               Also delete associated folders, configs, caches, skills, and state
  -y, --yes             Skip confirmation prompts
  --dry-run             Preview actions and folders without modifying or deleting anything
  -h, --help            Show help
USAGE
}

purge=0
skip_confirm=0
dry_run=0
args=()

while (( $# > 0 )); do
  case "$1" in
    --purge) purge=1; shift ;;
    -y|--yes) skip_confirm=1; shift ;;
    --dry-run) dry_run=1; shift ;;
    -h|--help|help) usage; exit 0 ;;
    -*)
      echo "devbox remove: unknown option '$1'" >&2
      usage >&2
      exit 2
      ;;
    *) args+=("$1"); shift ;;
  esac
done

export DRY_RUN="$dry_run"

confirm_if_needed() {
  local prompt_msg="$1"
  (( dry_run == 1 || skip_confirm == 1 )) && return 0
  confirm_action "$prompt_msg"
}

print_paths_with_sizes() {
  local path sz
  for path in "$@"; do
    sz="$(path_human_size "$path")"
    printf '  %s (%s)\n' "$path" "$sz"
  done
}

collect_ai_purge_paths() {
  local include_agents="$1"
  shift
  local tool path
  local -A seen=()
  for tool in "$@"; do
    while IFS= read -r path; do
      if [[ -n $path && -z ${seen[$path]:-} ]]; then
        seen[$path]=1
        printf '%s\n' "$path"
      fi
    done < <(collect_existing_ai_tool_paths "$tool")
  done
  if (( include_agents == 1 )) && [[ -e $HOME/.agents || -L $HOME/.agents ]]; then
    if [[ -z ${seen[$HOME/.agents]:-} ]]; then
      printf '%s\n' "$HOME/.agents"
    fi
  fi
}

would_clear_all_ai() {
  load_devbox_config
  local -a current=()
  local -A keep=()
  mapfile -t current < <(resolve_effective_ai_tools "$DEVBOX_CFG_WITHOUT_AI" "$DEVBOX_CFG_AI_TOOLS_SET" "$DEVBOX_CFG_AI_TOOLS")
  local item
  for item in "${current[@]}"; do
    [[ -n $item ]] && keep[$item]=1
  done
  for item in "$@"; do
    unset 'keep[$item]'
  done
  (( ${#keep[@]} == 0 ))
}

remove_ai_tools() {
  local mode="$1"
  shift
  local -a targets=("$@")
  (( ${#targets[@]} > 0 )) || return 0

  mise_inventory_load
  local -a unuse_specs=()
  local -A seen_specs=()
  local tool spec
  for tool in "${targets[@]}"; do
    while IFS= read -r spec; do
      [[ -n $spec ]] || continue
      if [[ -z ${seen_specs[$spec]:-} ]]; then
        seen_specs[$spec]=1
        unuse_specs+=("$spec")
      fi
    done < <(mise_matching_specs_for_tool "$tool")
  done

  local include_agents=0
  if [[ $mode == "all" ]] || would_clear_all_ai "${targets[@]}"; then
    include_agents=1
  fi

  local -a existing_paths=()
  mapfile -t existing_paths < <(collect_ai_purge_paths "$include_agents" "${targets[@]}")

  if [[ $mode == "all" ]]; then
    echo "This removes DevBox AI CLIs (${targets[*]}) and opts out of AI tools on future updates (node stays installed)."
  else
    echo "This removes AI CLI(s): ${targets[*]} (node stays installed)."
  fi

  if (( purge == 1 && ${#existing_paths[@]} > 0 )); then
    echo "The following folders/files will also be deleted:"
    print_paths_with_sizes "${existing_paths[@]}"
    confirm_if_needed "Remove ${targets[*]} and DELETE the folders listed above?" || exit 0
  elif [[ $mode == "all" ]]; then
    confirm_if_needed "Continue removing AI CLI tools?" || exit 0
  else
    confirm_if_needed "Continue removing ${targets[*]}?" || exit 0
  fi

  local mise_bin
  mise_bin="$(find_mise)"
  if [[ -n $mise_bin ]]; then
    mise_remove_tools "$mise_bin" "${unuse_specs[@]}"
  fi

  if (( dry_run == 0 )); then
    if [[ $mode == "all" ]]; then
      set_devbox_ai_tools ""
      echo "AI CLI tools removed (WITHOUT_AI=1 saved to $DEVBOX_CONFIG_FILE)."
    else
      remove_devbox_ai_tools "${targets[@]}"
      load_devbox_config
      if (( DEVBOX_CFG_WITHOUT_AI == 1 )); then
        echo "Removed ${targets[*]}. No AI CLIs remain (WITHOUT_AI=1 saved to $DEVBOX_CONFIG_FILE)."
      else
        echo "Removed ${targets[*]}. Remaining AI CLIs: $DEVBOX_CFG_AI_TOOLS"
      fi
    fi
  else
    echo "[dry-run] would update AI_TOOLS/WITHOUT_AI in $DEVBOX_CONFIG_FILE"
  fi

  if (( ${#existing_paths[@]} > 0 )); then
    if (( purge == 1 )); then
      for tool in "${targets[@]}"; do
        purge_ai_tool_paths "$tool"
      done
      if (( include_agents == 1 )) && [[ -e $HOME/.agents || -L $HOME/.agents ]]; then
        safe_rm_user_path "$HOME/.agents"
      fi
      if (( dry_run == 0 )); then
        echo "Deleted ${#existing_paths[@]} associated path(s)."
      fi
    elif (( dry_run == 0 )) && [[ -t 0 && -t 1 ]] && (( skip_confirm == 0 )); then
      echo "Associated folders/files found:"
      print_paths_with_sizes "${existing_paths[@]}"
      if confirm_action "Also delete these folders (configs, caches, skills, auth)?"; then
        for tool in "${targets[@]}"; do
          purge_ai_tool_paths "$tool"
        done
        if (( include_agents == 1 )) && [[ -e $HOME/.agents || -L $HOME/.agents ]]; then
          safe_rm_user_path "$HOME/.agents"
        fi
        echo "Deleted ${#existing_paths[@]} associated path(s)."
      fi
    else
      echo "Associated folders/files left in place:"
      print_paths_with_sizes "${existing_paths[@]}"
      echo "Tip: rerun with --purge or run 'devbox clean --orphans' to delete leftover folders."
    fi
  fi
}

pick_ai_tools_to_remove() {
  require_gum
  mise_inventory_load
  local -a options=() paths=()
  local -A label_to_id=()
  local tool label state display

  for tool in "${DEVBOX_AI_TOOLS[@]}"; do
    state="$(ai_tool_install_state "$tool")"
    label="$(ai_tool_label "$tool")"
    case "$state" in
      installed:*|unused:*)
        display="$label"
        options+=("$display")
        label_to_id[$display]="$tool"
        ;;
      *)
        mapfile -t paths < <(collect_existing_ai_tool_paths "$tool")
        if (( ${#paths[@]} > 0 )); then
          display="$label [folders only]"
          options+=("$display")
          label_to_id[$display]="$tool"
        fi
        ;;
    esac
  done

  if (( ${#options[@]} == 0 )); then
    echo "No AI CLIs are installed."
    exit 0
  fi

  local raw_choices=""
  gum_choose_multi raw_choices "Select AI CLIs to remove (x to select [✓], Enter to confirm)" "${options[@]}" || exit 0

  local -a chosen=()
  local line id
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    id="${label_to_id[$line]:-}"
    [[ -n $id ]] && chosen+=("$id")
  done <<<"$raw_choices"

  remove_ai_tools subset "${chosen[@]}"
}

remove_docker() {
  local sys_root="${DEVBOX_SYS_ROOT:-}"
  sys_root="${sys_root%/}"
  local -a docker_pkgs=(docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin)
  local -a data_paths=("${sys_root}/etc/docker/daemon.json" "${sys_root}/var/lib/docker" "${sys_root}/var/lib/containerd")
  local -a existing_data=()
  local p
  for p in "${data_paths[@]}"; do
    [[ -e $p || -L $p ]] && existing_data+=("$p")
  done

  echo "Removing Docker stops all running containers and disables Docker services."
  if (( purge == 1 && ${#existing_data[@]} > 0 )); then
    echo "WARNING: --purge will DELETE ALL Docker images, containers, and volumes:"
    print_paths_with_sizes "${existing_data[@]}"
    confirm_if_needed "Remove Docker and DELETE all images, containers, and volumes above?" || exit 0
  else
    confirm_if_needed "Continue removing Docker?" || exit 0
  fi

  if (( dry_run == 1 )); then
    echo "[dry-run] would disable/stop docker, docker.socket, containerd"
    echo "[dry-run] would purge installed packages among: ${docker_pkgs[*]}"
  else
    sudo systemctl disable --now docker docker.socket containerd 2>/dev/null || true
    local -a installed_pkgs=()
    local pkg status
    for pkg in "${docker_pkgs[@]}"; do
      status="$(dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null || true)"
      if [[ -n $status && $status != "not-installed" ]]; then
        installed_pkgs+=("$pkg")
      fi
    done
    if (( ${#installed_pkgs[@]} > 0 )); then
      sudo apt-get purge -y "${installed_pkgs[@]}"
    fi
  fi

  safe_rm_system_path "${sys_root}/etc/apt/sources.list.d/docker.list"
  safe_rm_system_path "${sys_root}/etc/apt/keyrings/docker.asc"
  set_devbox_config_flag WITHOUT_DOCKER 1

  if (( ${#existing_data[@]} > 0 )); then
    if (( purge == 1 )); then
      for p in "${existing_data[@]}"; do
        safe_rm_system_path "$p"
      done
    elif (( dry_run == 0 )) && [[ -t 0 && -t 1 ]] && (( skip_confirm == 0 )); then
      echo "WARNING: These paths contain Docker config, images, containers, and volumes:"
      print_paths_with_sizes "${existing_data[@]}"
      if confirm_action "Also DELETE all Docker images, containers, and volumes?"; then
        for p in "${existing_data[@]}"; do
          safe_rm_system_path "$p"
        done
      fi
    fi
  fi

  if (( dry_run == 0 )); then
    echo "Docker removed (WITHOUT_DOCKER=1 saved to $DEVBOX_CONFIG_FILE)."
  fi
}

remove_tailscale() {
  local sys_root="${DEVBOX_SYS_ROOT:-}"
  sys_root="${sys_root%/}"
  local state_path="${sys_root}/var/lib/tailscale"

  echo "Removing Tailscale cuts this server off your tailnet."
  echo "If you are connected over Tailscale SSH, run this from the console or another network."
  if (( purge == 1 )) && [[ -e $state_path || -L $state_path ]]; then
    echo "State path to delete: $state_path"
    confirm_if_needed "Remove Tailscale and DELETE $state_path?" || exit 0
  else
    confirm_if_needed "Continue removing Tailscale?" || exit 0
  fi

  if (( dry_run == 1 )); then
    echo "[dry-run] would run tailscale down, disable tailscaled, and purge tailscale package"
  else
    sudo tailscale down 2>/dev/null || true
    sudo systemctl disable tailscaled 2>/dev/null || true
    local ts_status
    ts_status="$(dpkg-query -W -f='${db:Status-Status}' tailscale 2>/dev/null || true)"
    if [[ -n $ts_status && $ts_status != "not-installed" ]]; then
      sudo apt-get purge -y tailscale
    fi
  fi

  safe_rm_system_path "${sys_root}/etc/apt/sources.list.d/tailscale.list"
  safe_rm_system_path "${sys_root}/usr/share/keyrings/tailscale-archive-keyring.gpg"
  set_devbox_config_flag WITHOUT_TAILSCALE 1

  if [[ -e $state_path || -L $state_path ]]; then
    if (( purge == 1 )); then
      safe_rm_system_path "$state_path"
    elif (( dry_run == 0 )) && [[ -t 0 && -t 1 ]] && (( skip_confirm == 0 )); then
      if confirm_action "Also DELETE Tailscale state directory ($state_path)?"; then
        safe_rm_system_path "$state_path"
      fi
    fi
  fi

  if (( dry_run == 0 )); then
    echo "Tailscale removed (WITHOUT_TAILSCALE=1 saved to $DEVBOX_CONFIG_FILE)."
  fi
}

remove_fonts() {
  local font_dir="$HOME/.local/share/fonts/JetBrainsMonoNerdFont"
  echo "This removes JetBrainsMono Nerd Font ($font_dir) and opts out on future updates."
  confirm_if_needed "Continue removing JetBrainsMono Nerd Font?" || exit 0
  if [[ -e $font_dir || -L $font_dir ]]; then
    safe_rm_user_path "$font_dir"
  fi
  if (( dry_run == 0 )) && command -v fc-cache >/dev/null 2>&1; then
    fc-cache -f "$HOME/.local/share/fonts" 2>/dev/null || true
  fi
  set_devbox_config_flag WITHOUT_FONTS 1
  if (( dry_run == 0 )); then
    echo "JetBrainsMono Nerd Font removed (WITHOUT_FONTS=1 saved to $DEVBOX_CONFIG_FILE)."
  fi
}

remove_node() {
  echo "WARNING: Node.js projects and npm-based tools may depend on global Node.js."
  confirm_if_needed "Continue removing global mise Node.js?" || exit 0
  local mise_bin
  mise_bin="$(find_mise)"
  if [[ -z $mise_bin ]]; then
    echo "mise is not installed." >&2
    exit 1
  fi
  mise_remove_tools "$mise_bin" node
  if (( dry_run == 0 )); then
    echo "Global Node.js removed via mise."
  fi
}

if (( ${#args[@]} == 0 )); then
  require_gum
  mise_inventory_load
  removable_ai_count=0
  for tool in "${DEVBOX_AI_TOOLS[@]}"; do
    state="$(ai_tool_install_state "$tool")"
    case "$state" in
      installed:*|unused:*) removable_ai_count=$((removable_ai_count + 1)) ;;
      *)
        mapfile -t _rem_paths < <(collect_existing_ai_tool_paths "$tool")
        if (( ${#_rem_paths[@]} > 0 )); then
          removable_ai_count=$((removable_ai_count + 1))
        fi
        ;;
    esac
  done

  menu_options=()
  if (( removable_ai_count > 0 )); then
    menu_options+=(
      "AI CLIs        Pick specific AI CLIs to remove ($removable_ai_count installed)"
      "All AI CLIs    Remove every DevBox AI CLI and opt out"
    )
  fi
  if component_is_installed docker; then
    menu_options+=("Docker         Remove Docker Engine, Compose, and opt out")
  fi
  if component_is_installed tailscale; then
    menu_options+=("Tailscale      Remove Tailscale from this server")
  fi
  if [[ -e $HOME/.local/share/fonts/JetBrainsMonoNerdFont ]]; then
    menu_options+=("Nerd Font      Remove JetBrainsMono Nerd Font (~150MB)")
  fi
  if mise_tool_global_version node >/dev/null 2>&1 || mise_tool_any_version node >/dev/null 2>&1; then
    menu_options+=("Node.js        Remove global mise Node.js")
  fi

  if (( ${#menu_options[@]} == 0 )); then
    echo "No optional components are currently installed."
    exit 0
  fi

  menu_options+=("<< Back        ")
  menu_height=$(( ${#menu_options[@]} + 2 ))
  choice="$(gum choose "${menu_options[@]}" \
    --height "$menu_height" --padding="0 2" --header "Remove components")" || exit_back

  case "$choice" in
    ""|"<< Back"*) exit_back ;;
    "AI CLIs"*) pick_ai_tools_to_remove; exit 0 ;;
    "All AI CLIs"*) args=(ai) ;;
    "Docker"*) args=(docker) ;;
    "Tailscale"*) args=(tailscale) ;;
    "Nerd Font"*) args=(fonts) ;;
    "Node.js"*) args=(node) ;;
  esac
fi

app="${args[0]}"
case "$app" in
  tailscale)
    (( ${#args[@]} == 1 )) || { echo "devbox remove tailscale accepts no extra targets" >&2; exit 2; }
    remove_tailscale
    ;;
  docker)
    (( ${#args[@]} == 1 )) || { echo "devbox remove docker accepts no extra targets" >&2; exit 2; }
    remove_docker
    ;;
  fonts)
    (( ${#args[@]} == 1 )) || { echo "devbox remove fonts accepts no extra targets" >&2; exit 2; }
    remove_fonts
    ;;
  node)
    (( ${#args[@]} == 1 )) || { echo "devbox remove node accepts no extra targets" >&2; exit 2; }
    remove_node
    ;;
  ai)
    if (( ${#args[@]} == 1 )); then
      remove_ai_tools all "${DEVBOX_AI_TOOLS[@]}"
    else
      declare -a sub_targets=()
      declare -A sub_seen=()
      for raw in "${args[@]:1}"; do
        id="$(canonical_ai_tool "$raw")" || {
          echo "devbox remove: unknown AI tool '$raw'" >&2
          echo "Try: ${DEVBOX_AI_TOOLS[*]}" >&2
          exit 2
        }
        if [[ -z ${sub_seen[$id]:-} ]]; then
          sub_seen[$id]=1
          sub_targets+=("$id")
        fi
      done
      remove_ai_tools subset "${sub_targets[@]}"
    fi
    ;;
  *)
    declare -a tool_targets=()
    declare -A tool_seen=()
    for raw in "${args[@]}"; do
      if ! id="$(canonical_ai_tool "$raw")"; then
        echo "devbox remove: unknown component '$raw'" >&2
        echo "Try: ai, docker, tailscale, fonts, node, or an AI tool (${DEVBOX_AI_TOOLS[*]})" >&2
        exit 2
      fi
      if [[ -z ${tool_seen[$id]:-} ]]; then
        tool_seen[$id]=1
        tool_targets+=("$id")
      fi
    done
    remove_ai_tools subset "${tool_targets[@]}"
    ;;
esac
