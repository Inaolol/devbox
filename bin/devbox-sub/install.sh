#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=bin/devbox-sub/common.sh
source "$DEVBOX_PATH/bin/devbox-sub/common.sh"
# shellcheck source=scripts/lib.sh
source "$DEVBOX_PATH/scripts/lib.sh"

usage() {
  cat <<'USAGE'
Usage: devbox install [component|ai-tool ...]

Components:
  ai [tool ...|--all]   Install AI CLIs (interactive picker, specific tools, or all)
  docker                Docker Engine, Compose, and log rotation
  tailscale             Mesh VPN / private tailnet
  fonts                 JetBrainsMono Nerd Font (local GUI terminals)
  node                  Node.js via mise
  configs               Re-apply DevBox shell, herdr, tmux, and Neovim configs
  all                   Re-run every default installer (including Docker, Tailscale, AI, and fonts)

AI CLIs (can be passed directly or after 'ai'):
  opencode, claude-code (claude), codex, antigravity-cli (agy), pi, hunk
USAGE
}

install_ai_subset() {
  local -a targets=()
  local -A seen=()
  local arg id
  for arg in "$@"; do
    id="$(canonical_ai_tool "$arg")" || {
      echo "devbox install: unknown AI tool '$arg'" >&2
      echo "Try: ${DEVBOX_AI_TOOLS[*]}" >&2
      exit 2
    }
    if [[ -z ${seen[$id]:-} ]]; then
      seen[$id]=1
      targets+=("$id")
    fi
  done

  (( ${#targets[@]} > 0 )) || return 0

  local mise_bin
  mise_bin="$(find_mise)"
  if [[ -z $mise_bin ]]; then
    echo "mise is not installed. Run 'devbox install all' first." >&2
    exit 1
  fi

  local -a skill_dirs=("$HOME/.agents/skills")
  local -a mise_specs=(node)
  local tool dir spec
  for tool in "${targets[@]}"; do
    while IFS= read -r dir; do
      [[ -n $dir ]] && skill_dirs+=("$dir")
    done < <(ai_tool_skill_dirs "$tool")
    spec="$(ai_tool_mise_spec "$tool")"
    mise_specs+=("$spec")
  done

  mkdir -p "${skill_dirs[@]}"
  "$mise_bin" use --global --yes "${mise_specs[@]}"
  add_devbox_ai_tools "${targets[@]}"
  echo "Installed AI CLIs: ${targets[*]}"
}

pick_ai_tools_interactive() {
  require_gum
  mise_inventory_load
  local -a options=()
  local -A label_to_id=()
  local tool label state
  for tool in "${DEVBOX_AI_TOOLS[@]}"; do
    state="$(ai_tool_install_state "$tool")"
    case "$state" in
      installed:*) continue ;;
    esac
    label="$(ai_tool_label "$tool")"
    options+=("$label")
    label_to_id[$label]="$tool"
  done

  if (( ${#options[@]} == 0 )); then
    echo "All AI CLIs are already installed."
    exit 0
  fi

  local raw_choices=""
  gum_choose_multi raw_choices "Select AI CLIs to install (x to select [✓], Enter to confirm)" "${options[@]}" || exit 0

  local -a chosen=()
  local line id
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    id="${label_to_id[$line]:-}"
    [[ -n $id ]] && chosen+=("$id")
  done <<<"$raw_choices"

  install_ai_subset "${chosen[@]}"
}

app="${1:-}"
case "$app" in
  -h|--help|help) usage; exit 0 ;;
esac

if [[ -z $app ]]; then
  require_gum
  mise_inventory_load
  missing_ai_count=0
  for tool in "${DEVBOX_AI_TOOLS[@]}"; do
    state="$(ai_tool_install_state "$tool")"
    case "$state" in
      installed:*) ;;
      *) missing_ai_count=$((missing_ai_count + 1)) ;;
    esac
  done

  menu_options=()
  if (( missing_ai_count > 0 )); then
    menu_options+=("AI CLIs        Choose AI CLIs to install ($missing_ai_count available)")
  fi
  if ! component_is_installed docker; then
    menu_options+=("Docker         Docker Engine, Compose, and log rotation")
  fi
  if ! component_is_installed tailscale; then
    menu_options+=("Tailscale      Mesh VPN / private tailnet")
  fi
  if ! component_is_installed fonts; then
    menu_options+=("Nerd Font      JetBrainsMono Nerd Font (local GUI terminals)")
  fi
  if ! component_is_installed node; then
    menu_options+=("Node.js        Global Node.js via mise")
  fi
  menu_options+=(
    "Configs        Re-apply DevBox shell, herdr, tmux, and Neovim configs"
    "> All          Re-run every default installer"
    "<< Back        "
  )

  menu_height=$(( ${#menu_options[@]} + 2 ))
  choice="$(gum choose "${menu_options[@]}" \
    --height "$menu_height" --padding="0 2" --header "Install components")" || exit_back

  case "$choice" in
    ""|"<< Back"*) exit_back ;;
    "> All"*) app="all" ;;
    "AI CLIs"*) pick_ai_tools_interactive; exit 0 ;;
    "Docker"*) app="docker" ;;
    "Tailscale"*) app="tailscale" ;;
    "Nerd Font"*) app="fonts" ;;
    "Node.js"*) app="node" ;;
    "Configs"*) app="configs" ;;
  esac
fi

case "$app" in
  docker)
    "$DEVBOX_PATH/install.sh" --only docker
    ;;
  tailscale)
    "$DEVBOX_PATH/install.sh" --only tailscale
    ;;
  configs)
    "$DEVBOX_PATH/install.sh" --only configs
    ;;
  fonts)
    # shellcheck source=scripts/install-terminal.sh
    source "$DEVBOX_PATH/scripts/install-terminal.sh"
    WITHOUT_FONTS=0
    install_nerd_font
    set_devbox_config_flag WITHOUT_FONTS 0
    echo "JetBrainsMono Nerd Font installed (WITHOUT_FONTS=0 saved to $DEVBOX_CONFIG_FILE)."
    ;;
  node)
    mise_bin="$(find_mise)"
    if [[ -z $mise_bin ]]; then
      echo "mise is not installed. Run 'devbox install all' first." >&2
      exit 1
    fi
    "$mise_bin" use --global --yes node
    ;;
  all)
    "$DEVBOX_PATH/install.sh" --with-docker --with-tailscale --with-ai --ai-tools all --with-fonts --yes
    ;;
  ai)
    shift
    if (( $# == 0 )); then
      if [[ -t 0 && -t 1 ]] && command -v gum >/dev/null 2>&1; then
        pick_ai_tools_interactive
      else
        "$DEVBOX_PATH/install.sh" --only ai
      fi
    elif [[ $1 == "--all" ]] && (( $# == 1 )); then
      "$DEVBOX_PATH/install.sh" --only ai --ai-tools all
    else
      install_ai_subset "$@"
    fi
    ;;
  *)
    if canonical_ai_tool "$app" >/dev/null 2>&1; then
      install_ai_subset "$@"
    else
      echo "devbox install: unknown component '$app'" >&2
      echo "Try: ai, docker, tailscale, fonts, node, configs, all, or an AI tool (${DEVBOX_AI_TOOLS[*]})" >&2
      exit 2
    fi
    ;;
esac
