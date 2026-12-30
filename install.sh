#!/usr/bin/env bash
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ONLY=""
CLI_WITHOUT_AI=""
CLI_WITHOUT_TAILSCALE=""
CLI_WITHOUT_DOCKER=""
CLI_WITHOUT_FONTS=""
CLI_AI_TOOLS_SET=0
CLI_AI_TOOLS_RAW=""
CLI_AI_TOOLS_CSV=""
NON_INTERACTIVE=0
FORCE_INTERACTIVE=0
WITHOUT_AI=0
WITHOUT_TAILSCALE=0
WITHOUT_DOCKER=0
WITHOUT_FONTS=0
AI_TOOLS_CSV=""
AI_TOOLS_EFFECTIVE_SET=0
DRY_RUN=0
STATE_DIR="$HOME/.local/state/devbox"
INSTALL_MARKER="$STATE_DIR/installed"

usage() {
  cat <<'USAGE'
Usage: ./install.sh [options]

Options:
  --only COMPONENT       Install one component: base, docker, tailscale, terminal, ai, configs, services
  --ai-tools LIST        Comma-separated AI CLIs (opencode, claude-code, codex, antigravity-cli, pi, hunk), 'all', or 'none'
  --with-ai              Include AI command line tools (overrides saved preference)
  --without-ai           Skip AI command line tools
  --with-docker          Include Docker Engine and Compose (overrides saved preference)
  --without-docker       Skip Docker Engine and Compose
  --with-tailscale       Include Tailscale (overrides saved preference)
  --without-tailscale    Skip Tailscale
  --with-fonts           Include JetBrainsMono Nerd Font (overrides saved preference)
  --without-fonts        Skip JetBrainsMono Nerd Font
  -y, --yes              Skip interactive prompts and use defaults/flags
  --non-interactive      Alias for --yes
  --interactive          Force interactive prompts (even with --dry-run)
  --dry-run              Print commands without executing them
  -h, --help             Show help
USAGE
}

while (( $# > 0 )); do
  case "$1" in
    --only)
      if (( $# < 2 )) || [[ $2 == -* ]]; then
        echo "Option --only requires a component name." >&2
        usage >&2
        exit 2
      fi
      ONLY="$2"
      shift 2
      ;;
    --ai-tools)
      if (( $# < 2 )) || [[ $2 == -* ]]; then
        echo "Option --ai-tools requires a comma-separated list, 'all', or 'none'." >&2
        usage >&2
        exit 2
      fi
      CLI_AI_TOOLS_RAW="$2"
      CLI_AI_TOOLS_SET=1
      shift 2
      ;;
    --with-ai) CLI_WITHOUT_AI=0; shift ;;
    --without-ai) CLI_WITHOUT_AI=1; shift ;;
    --with-docker) CLI_WITHOUT_DOCKER=0; shift ;;
    --without-docker) CLI_WITHOUT_DOCKER=1; shift ;;
    --with-tailscale) CLI_WITHOUT_TAILSCALE=0; shift ;;
    --without-tailscale) CLI_WITHOUT_TAILSCALE=1; shift ;;
    --with-fonts) CLI_WITHOUT_FONTS=0; shift ;;
    --without-fonts) CLI_WITHOUT_FONTS=1; shift ;;
    -y|--yes|--non-interactive) NON_INTERACTIVE=1; shift ;;
    --interactive) FORCE_INTERACTIVE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

DEVBOX_COMPONENTS=(base docker tailscale terminal ai configs services)

known_component() {
  local name
  for name in "${DEVBOX_COMPONENTS[@]}"; do
    [[ $1 == "$name" ]] && return 0
  done
  return 1
}

if [[ -n $ONLY ]] && ! known_component "$ONLY"; then
  echo "Unknown component: $ONLY (expected: ${DEVBOX_COMPONENTS[*]})" >&2
  usage >&2
  exit 2
fi

if [[ -f $INSTALL_MARKER ]]; then
  DEVBOX_UPDATE=1
else
  DEVBOX_UPDATE=0
fi

export REPO_ROOT DRY_RUN DEVBOX_UPDATE
# shellcheck source=scripts/lib.sh
source "$REPO_ROOT/scripts/lib.sh"

if (( CLI_AI_TOOLS_SET == 1 )); then
  if ! CLI_AI_TOOLS_CSV="$(normalize_ai_tools_csv "$CLI_AI_TOOLS_RAW")"; then
    echo "Invalid --ai-tools value: '$CLI_AI_TOOLS_RAW' (expected comma-separated: ${DEVBOX_AI_TOOLS[*]}, all, or none)" >&2
    exit 2
  fi
fi

if [[ $CLI_WITHOUT_AI == "1" && $CLI_AI_TOOLS_SET == "1" && -n $CLI_AI_TOOLS_CSV ]]; then
  echo "Cannot combine --without-ai with a non-empty --ai-tools list." >&2
  exit 2
fi
if [[ $CLI_WITHOUT_AI == "0" && $CLI_AI_TOOLS_SET == "1" && -z $CLI_AI_TOOLS_CSV ]]; then
  echo "Cannot combine --with-ai with --ai-tools none." >&2
  exit 2
fi

load_devbox_config
WITHOUT_AI="${CLI_WITHOUT_AI:-$DEVBOX_CFG_WITHOUT_AI}"
WITHOUT_TAILSCALE="${CLI_WITHOUT_TAILSCALE:-$DEVBOX_CFG_WITHOUT_TAILSCALE}"
WITHOUT_DOCKER="${CLI_WITHOUT_DOCKER:-$DEVBOX_CFG_WITHOUT_DOCKER}"
WITHOUT_FONTS="${CLI_WITHOUT_FONTS:-$DEVBOX_CFG_WITHOUT_FONTS}"

if (( CLI_AI_TOOLS_SET == 1 )); then
  AI_TOOLS_CSV="$CLI_AI_TOOLS_CSV"
  AI_TOOLS_EFFECTIVE_SET=1
  if [[ -z $AI_TOOLS_CSV ]]; then
    WITHOUT_AI=1
  elif [[ -z $CLI_WITHOUT_AI ]]; then
    WITHOUT_AI=0
  fi
elif [[ $ONLY == "ai" ]]; then
  if (( DEVBOX_CFG_AI_TOOLS_SET == 1 )) && [[ -n $DEVBOX_CFG_AI_TOOLS ]]; then
    AI_TOOLS_CSV="$DEVBOX_CFG_AI_TOOLS"
  else
    AI_TOOLS_CSV="$(default_ai_tools_csv)"
  fi
  AI_TOOLS_EFFECTIVE_SET=1
  WITHOUT_AI=0
elif [[ $CLI_WITHOUT_AI == "0" && $DEVBOX_CFG_AI_TOOLS_SET == "1" && -z $DEVBOX_CFG_AI_TOOLS ]]; then
  AI_TOOLS_CSV="$(default_ai_tools_csv)"
  AI_TOOLS_EFFECTIVE_SET=1
else
  AI_TOOLS_CSV="$DEVBOX_CFG_AI_TOOLS"
  AI_TOOLS_EFFECTIVE_SET="$DEVBOX_CFG_AI_TOOLS_SET"
fi

has_prompt_tty() {
  local prompt_tty="${DEVBOX_PROMPT_TTY:-/dev/tty}"
  if [[ $prompt_tty != "/dev/tty" ]]; then
    [[ -r $prompt_tty ]]
  else
    has_tty
  fi
}

should_prompt_install() {
  (( FORCE_INTERACTIVE == 1 )) && return 0
  (( DEVBOX_UPDATE == 0 )) || return 1
  [[ -z $ONLY ]] || return 1
  (( NON_INTERACTIVE == 0 )) || return 1
  (( ${DEVBOX_NONINTERACTIVE:-0} == 0 )) || return 1
  [[ -z ${CI:-} ]] || return 1
  (( DRY_RUN == 0 )) || return 1
  [[ -t 1 ]] || return 1
  has_prompt_tty
}

_prompt_read() {
  local prompt_text="$1" prompt_tty="$2" __out_var="$3" answer=""
  if [[ $prompt_tty == "/dev/tty" ]]; then
    printf '%s' "$prompt_text" >/dev/tty
  else
    printf '%s' "$prompt_text" >&2
  fi
  IFS= read -r answer <&3 || true
  printf -v "$__out_var" '%s' "$answer"
}

_prompt_ai_tool_selection() {
  local prompt_tty="$1" tool label ans=""
  local -a chosen=()
  for tool in "${DEVBOX_AI_TOOLS[@]}"; do
    label="$(ai_tool_label "$tool")"
    _prompt_read "  Do you want $label ($tool)? [y/N] " "$prompt_tty" ans
    if [[ $ans == [yY] || $ans == [yY][eE][sS] ]]; then
      chosen+=("$tool")
    fi
  done

  if (( ${#chosen[@]} == 0 )); then
    WITHOUT_AI=1
    AI_TOOLS_CSV=""
  else
    local joined=""
    for tool in "${chosen[@]}"; do
      if [[ -z $joined ]]; then
        joined="$tool"
      else
        joined="${joined},${tool}"
      fi
    done
    WITHOUT_AI=0
    AI_TOOLS_CSV="$joined"
  fi
  AI_TOOLS_EFFECTIVE_SET=1
}

prompt_install_choices() {
  local prompt_tty="${DEVBOX_PROMPT_TTY:-/dev/tty}"
  has_prompt_tty || return 0
  exec 3<"$prompt_tty"

  local ans=""
  if [[ -z $CLI_WITHOUT_DOCKER ]]; then
    _prompt_read "Install Docker Engine & Compose? [Y/n] " "$prompt_tty" ans
    if [[ $ans == [nN] || $ans == [nN][oO] ]]; then
      WITHOUT_DOCKER=1
    else
      WITHOUT_DOCKER=0
    fi
  fi

  if [[ -z $CLI_WITHOUT_TAILSCALE ]]; then
    _prompt_read "Install Tailscale VPN? [Y/n] " "$prompt_tty" ans
    if [[ $ans == [nN] || $ans == [nN][oO] ]]; then
      WITHOUT_TAILSCALE=1
    else
      WITHOUT_TAILSCALE=0
    fi
  fi

  if [[ -z $CLI_WITHOUT_AI ]] && (( CLI_AI_TOOLS_SET == 0 )); then
    _prompt_read "Install AI CLI tools? (y = choose tools, a = all, n = skip) [Y/a/n] " "$prompt_tty" ans
    case "$ans" in
      [nN]|[nN][oO])
        WITHOUT_AI=1
        AI_TOOLS_CSV=""
        AI_TOOLS_EFFECTIVE_SET=1
        ;;
      [aA]|[aA][lL][lL])
        WITHOUT_AI=0
        AI_TOOLS_CSV="$(default_ai_tools_csv)"
        AI_TOOLS_EFFECTIVE_SET=1
        ;;
      *)
        _prompt_ai_tool_selection "$prompt_tty"
        ;;
    esac
  elif [[ $CLI_WITHOUT_AI == "0" ]] && (( CLI_AI_TOOLS_SET == 0 )); then
    _prompt_ai_tool_selection "$prompt_tty"
  fi

  if [[ -z $CLI_WITHOUT_FONTS ]]; then
    _prompt_read "Install JetBrainsMono Nerd Font locally (only needed for local GUI terminals, not SSH)? [y/N] " "$prompt_tty" ans
    if [[ $ans == [yY] || $ans == [yY][eE][sS] ]]; then
      WITHOUT_FONTS=0
    else
      WITHOUT_FONTS=1
    fi
  fi

  exec 3<&-
}

detect_supported_os
require_non_root

if should_prompt_install; then
  prompt_install_choices
fi

SELECTED_AI_TOOLS=()
mapfile -t SELECTED_AI_TOOLS < <(resolve_effective_ai_tools "$WITHOUT_AI" "$AI_TOOLS_EFFECTIVE_SET" "$AI_TOOLS_CSV")
DEVBOX_SELECTED_AI_TOOLS=""
for _ai_tool in "${SELECTED_AI_TOOLS[@]}"; do
  if [[ -z $DEVBOX_SELECTED_AI_TOOLS ]]; then
    DEVBOX_SELECTED_AI_TOOLS="$_ai_tool"
  else
    DEVBOX_SELECTED_AI_TOOLS="${DEVBOX_SELECTED_AI_TOOLS},${_ai_tool}"
  fi
done
unset _ai_tool

export DEVBOX_SELECTED_AI_TOOLS WITHOUT_FONTS

require_sudo

export DEVBOX_INSTALL_LOG_FILE="${DEVBOX_INSTALL_LOG_FILE:-$STATE_DIR/install.log}"
if (( DRY_RUN == 0 )); then
  install_start_log
fi
trap cleanup_temp_dirs EXIT
trap 'status=$?; (( DRY_RUN == 0 )) && install_fail_log "$status" "$BASH_COMMAND"; exit "$status"' ERR

# shellcheck source=scripts/install-base.sh
source "$REPO_ROOT/scripts/install-base.sh"
# shellcheck source=scripts/install-docker.sh
source "$REPO_ROOT/scripts/install-docker.sh"
# shellcheck source=scripts/install-tailscale.sh
source "$REPO_ROOT/scripts/install-tailscale.sh"
# shellcheck source=scripts/install-terminal.sh
source "$REPO_ROOT/scripts/install-terminal.sh"
# shellcheck source=scripts/install-ai.sh
source "$REPO_ROOT/scripts/install-ai.sh"
# shellcheck source=scripts/install-configs.sh
source "$REPO_ROOT/scripts/install-configs.sh"
# shellcheck source=scripts/install-services.sh
source "$REPO_ROOT/scripts/install-services.sh"
# shellcheck source=scripts/migrations.sh
source "$REPO_ROOT/scripts/migrations.sh"

component_enabled() {
  local name="$1"
  if [[ -n $ONLY ]]; then
    [[ $ONLY == "$name" ]]
    return $?
  fi
  case "$name" in
    docker) (( WITHOUT_DOCKER == 0 )) ;;
    tailscale) (( WITHOUT_TAILSCALE == 0 )) ;;
    ai) (( WITHOUT_AI == 0 )) ;;
    *) return 0 ;;
  esac
}

component_label() {
  case "$1" in
    base) printf 'Base system packages, OpenSSH, and SSH keepalives' ;;
    docker) printf 'Docker Engine, Compose, and log rotation' ;;
    tailscale) printf 'Tailscale VPN' ;;
    terminal) printf 'Terminal tools, Herdr, Neovim, Nerd Font, and mise' ;;
    ai) printf 'AI CLI tools via mise' ;;
    configs)
      if (( DEVBOX_UPDATE == 1 )) && [[ -z $ONLY ]]; then
        printf 'Refresh managed herdr, tmux, and starship configs'
      else
        printf 'Shell, herdr, tmux, and LazyVim configs'
      fi
      ;;
    services) printf 'DevBox CLI and onboarding helpers' ;;
  esac
}

active_steps=()
skipped_steps=()
ai_enabled=0
for name in "${DEVBOX_COMPONENTS[@]}"; do
  if component_enabled "$name"; then
    active_steps+=("$name")
    [[ $name == "ai" ]] && ai_enabled=1
  elif [[ -z $ONLY ]]; then
    skipped_steps+=("$name")
  fi
done

mode_label="Fresh install"
(( DEVBOX_UPDATE == 1 )) && mode_label="Update"
(( DRY_RUN == 1 )) && mode_label="$mode_label (dry-run)"

log "DevBox — $mode_label"
printf '  System:     %s (%s)\n' "$OS_PRETTY_NAME" "$OS_ARCHITECTURE"
printf '  Components: %s\n' "${active_steps[*]}"
if (( ai_enabled == 1 && ${#SELECTED_AI_TOOLS[@]} > 0 )); then
  printf '  AI tools:   %s\n' "${SELECTED_AI_TOOLS[*]}"
fi
if (( ${#skipped_steps[@]} > 0 )); then
  printf '  Skipped:    %s\n' "${skipped_steps[*]}"
fi

APT_REPOS_PREPARED=0
if [[ -z $ONLY ]] && command -v curl >/dev/null 2>&1; then
  log "Preparing APT repositories"
  repo_specs=()
  if (( WITHOUT_DOCKER == 0 )); then
    mapfile -t -O "${#repo_specs[@]}" repo_specs < <(docker_apt_repo_specs)
  fi
  if (( WITHOUT_TAILSCALE == 0 )); then
    mapfile -t -O "${#repo_specs[@]}" repo_specs < <(tailscale_apt_repo_specs)
  fi
  mapfile -t -O "${#repo_specs[@]}" repo_specs < <(terminal_apt_repo_specs)
  setup_apt_repos "${repo_specs[@]}"
  APT_REPOS_PREPARED=1
fi

if (( DEVBOX_UPDATE == 1 )) && [[ -z $ONLY ]]; then
  run_migrations
  log "Upgrading system APT packages"
  upgrade_apt_packages
fi

step_index=0
total_steps="${#active_steps[@]}"
mise_component_ran=0
for name in "${active_steps[@]}"; do
  step_index=$((step_index + 1))
  step_header "$step_index" "$total_steps" "$(component_label "$name")"
  case "$name" in
    base) install_base ;;
    docker) install_docker ;;
    tailscale) install_tailscale ;;
    terminal)
      install_terminal
      mise_component_ran=1
      ;;
    ai)
      install_ai
      mise_component_ran=1
      ;;
    configs)
      if (( DEVBOX_UPDATE == 0 )) || [[ -n $ONLY ]]; then
        install_configs
      else
        refresh_configs
      fi
      ;;
    services) install_services ;;
  esac
done

if (( DEVBOX_UPDATE == 1 && mise_component_ran == 1 )); then
  log "Upgrading global mise tools"
  upgrade_mise_tools
fi

if (( DRY_RUN == 0 )); then
  mkdir -p "$STATE_DIR"
  touch "$INSTALL_MARKER"
  if [[ -z $ONLY ]]; then
    load_devbox_config
    DEVBOX_CFG_WITHOUT_AI="$WITHOUT_AI"
    DEVBOX_CFG_WITHOUT_TAILSCALE="$WITHOUT_TAILSCALE"
    DEVBOX_CFG_WITHOUT_DOCKER="$WITHOUT_DOCKER"
    DEVBOX_CFG_WITHOUT_FONTS="$WITHOUT_FONTS"
    if (( AI_TOOLS_EFFECTIVE_SET == 1 )); then
      DEVBOX_CFG_AI_TOOLS="$AI_TOOLS_CSV"
      DEVBOX_CFG_AI_TOOLS_SET=1
    fi
    save_devbox_config
    if (( DEVBOX_UPDATE == 0 )); then
      mark_migrations_applied
    fi
  elif [[ $ONLY == "docker" ]]; then
    set_devbox_config_flag WITHOUT_DOCKER 0
  elif [[ $ONLY == "tailscale" ]]; then
    set_devbox_config_flag WITHOUT_TAILSCALE 0
  elif [[ $ONLY == "ai" ]]; then
    if (( CLI_AI_TOOLS_SET == 1 )); then
      set_devbox_ai_tools "$AI_TOOLS_CSV"
    elif (( DEVBOX_CFG_AI_TOOLS_SET == 1 )) && [[ -z $DEVBOX_CFG_AI_TOOLS ]]; then
      set_devbox_ai_tools "$(default_ai_tools_csv)"
    else
      set_devbox_config_flag WITHOUT_AI 0
    fi
  fi
  install_end_log
fi
log "DevBox installation complete!"
if (( DEVBOX_UPDATE == 0 )); then
  printf '  Next steps:\n'
  printf '    1. Open a new login shell (loads PATH, Starship prompt, and Docker group)\n'
  printf '    2. Run \033[1mdevbox setup\033[0m to connect Git, GitHub, Tailscale, and SSH\n'
  printf '    3. Optional: run \033[1mdevbox startup herdr\033[0m (or \033[1mtmux\033[0m) to auto-attach on SSH login (off by default)\n'
  printf '    4. Run \033[1mherdr --remote user@this-server\033[0m from your laptop, or \033[1mdevbox\033[0m for the menu\n'
  printf '    Note: Over SSH, set your local terminal font to JetBrainsMono Nerd Font for prompt icons.\n'
else
  printf '  Open a new login shell if any updated tools or Docker settings changed.\n'
fi
