#!/usr/bin/env bash
set -Eeuo pipefail

DEVBOX_PATH="${DEVBOX_PATH:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=scripts/lib.sh
source "$DEVBOX_PATH/scripts/lib.sh"

usage() {
  cat <<'USAGE'
Usage: devbox doctor

Run a fast, read-only health check of DevBox services, shell setup, onboarding, and state.
USAGE
}

if (( $# > 0 )); then
  case "$1" in
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      echo "devbox doctor: unknown option '$1'" >&2
      usage >&2
      exit 2
      ;;
  esac
fi

if [[ -t 1 ]]; then
  _c_ok=$'\033[1;32m'
  _c_warn=$'\033[1;33m'
  _c_err=$'\033[1;31m'
  _c_bold=$'\033[1m'
  _c_reset=$'\033[0m'
else
  _c_ok=""
  _c_warn=""
  _c_err=""
  _c_bold=""
  _c_reset=""
fi

errors=0
warnings=0
hints=()

section() { printf '\n%s%s%s\n' "$_c_bold" "$1" "$_c_reset"; }
ok() { printf '  %s✓%s %s\n' "$_c_ok" "$_c_reset" "$1"; }
warn_item() {
  warnings=$((warnings + 1))
  printf '  %s!%s %s\n' "$_c_warn" "$_c_reset" "$1"
}
err_item() {
  errors=$((errors + 1))
  printf '  %s✗%s %s\n' "$_c_err" "$_c_reset" "$1"
}
add_hint() {
  local existing
  for existing in "${hints[@]}"; do
    [[ $existing == "$1" ]] && return 0
  done
  hints+=("$1")
}

check_os_and_arch() {
  local os_release_file="${OS_RELEASE_FILE:-/etc/os-release}"
  local arch="${OS_ARCHITECTURE:-}"
  if [[ -z $arch ]]; then
    if command -v dpkg >/dev/null 2>&1; then
      arch="$(dpkg --print-architecture 2>/dev/null || uname -m)"
    else
      arch="$(uname -m)"
    fi
  fi

  if [[ -r $os_release_file ]]; then
    local ID="" VERSION_ID="" PRETTY_NAME=""
    # shellcheck disable=SC1090
    source "$os_release_file"
    local os_label="${PRETTY_NAME:-${ID:-unknown} ${VERSION_ID:-}}"
    case "${ID:-}" in
      ubuntu|debian) ok "OS: $os_label ($arch)" ;;
      *) warn_item "OS: $os_label ($arch) (expected Ubuntu or Debian)" ;;
    esac
  else
    warn_item "OS: cannot read $os_release_file ($arch)"
  fi
}

check_system_and_services() {
  section "System & Services"
  check_os_and_arch

  if command -v systemctl >/dev/null 2>&1; then
    if systemctl is-active --quiet ssh 2>/dev/null ||
      systemctl is-active --quiet ssh.socket 2>/dev/null ||
      systemctl is-active --quiet sshd 2>/dev/null; then
      ok "SSH service: active"
    else
      err_item "SSH service: inactive"
      add_hint "sudo systemctl enable --now ssh"
    fi

    if (( DEVBOX_CFG_WITHOUT_DOCKER == 1 )); then
      ok "Docker: skipped (WITHOUT_DOCKER=1)"
    elif systemctl is-active --quiet docker 2>/dev/null; then
      ok "Docker service: active"
    else
      err_item "Docker service: inactive"
      add_hint "sudo systemctl enable --now docker"
    fi
  else
    warn_item "Services: systemctl not available"
  fi

  if (( DEVBOX_CFG_WITHOUT_DOCKER == 0 )); then
    local current_user="${USER:-$(id -un)}"
    if id -nG "$current_user" 2>/dev/null | grep -qw 'docker'; then
      ok "Docker group: $current_user is in docker group"
    else
      warn_item "Docker group: $current_user is not in docker group"
      add_hint "newgrp docker  # or open a new login shell"
    fi
  fi

  local pam_env="${PAM_ENV_FILE:-/etc/security/pam_env.conf}"
  if [[ -r $pam_env ]] && grep -q 'mise/shims' "$pam_env"; then
    ok "PAM PATH: mise/shims configured in $pam_env"
  else
    warn_item "PAM PATH: mise/shims missing in $pam_env"
    add_hint "./install.sh --only base"
  fi
}

check_shell_and_multiplexer() {
  section "Shell & Multiplexer"

  local startup_file="$HOME/.config/devbox/startup"
  local startup_mode="off"
  if [[ -r $startup_file ]]; then
    IFS= read -r startup_mode <"$startup_file" || true
    case "$startup_mode" in
      herdr|tmux) ok "Startup mode: $startup_mode" ;;
      ""|off) ok "Startup mode: off" ;;
      *)
        warn_item "Startup mode: unrecognized value '$startup_mode' in $startup_file"
        add_hint "devbox startup off"
        ;;
    esac
  else
    ok "Startup mode: off"
  fi

  local bashrc="$HOME/.bashrc"
  local refs_startup_sh=0
  if [[ -f $bashrc ]] && grep -q '\.config/devbox/startup' "$bashrc"; then
    ok "Bash hook: ~/.bashrc wires ~/.config/devbox/startup"
    if grep -q 'startup\.sh' "$bashrc"; then
      refs_startup_sh=1
    fi
  else
    warn_item "Bash hook: ~/.bashrc missing ~/.config/devbox/startup hook"
    add_hint "devbox update"
  fi

  local startup_sh="$HOME/.config/devbox/startup.sh"
  if (( refs_startup_sh == 1 )); then
    if [[ -r $startup_sh ]]; then
      ok "Startup script: $startup_sh present"
    else
      err_item "Startup script: $startup_sh missing (referenced by ~/.bashrc)"
      add_hint "devbox install configs"
    fi
  elif [[ -r $startup_sh ]]; then
    ok "Startup script: $startup_sh present"
  fi

  local bin mise_name
  local -a present_bins=() missing_optional=()
  if command -v mise >/dev/null 2>&1; then
    present_bins+=(mise)
  else
    err_item "Core binary missing from PATH: mise"
    add_hint "devbox install all"
  fi

  local -A core_mise_map=([herdr]=herdr [nvim]=neovim [starship]=starship)
  for bin in herdr tmux nvim starship gh gum; do
    mise_name="${core_mise_map[$bin]:-}"
    if [[ -n $mise_name ]]; then
      if mise_tool_global_version "$mise_name" >/dev/null 2>&1 || non_shim_binary_path "$bin" >/dev/null 2>&1; then
        present_bins+=("$bin")
      else
        missing_optional+=("$bin")
      fi
    elif command -v "$bin" >/dev/null 2>&1; then
      present_bins+=("$bin")
    else
      missing_optional+=("$bin")
    fi
  done

  if (( ${#present_bins[@]} > 0 )); then
    ok "Core binaries on PATH: ${present_bins[*]}"
  fi
  if (( ${#missing_optional[@]} > 0 )); then
    warn_item "Binaries missing from PATH: ${missing_optional[*]}"
    add_hint "Open a new login shell or run 'devbox install all'"
  fi
}

check_onboarding() {
  section "Onboarding"

  local git_name="" git_email=""
  if command -v git >/dev/null 2>&1; then
    git_name="$(git config --global --get user.name 2>/dev/null || true)"
    git_email="$(git config --global --get user.email 2>/dev/null || true)"
  fi
  if [[ -n $git_name && -n $git_email ]]; then
    ok "Git identity: $git_name <$git_email>"
  else
    warn_item "Git identity: not configured"
    add_hint "devbox setup git"
  fi

  if command -v gh >/dev/null 2>&1; then
    if gh auth status >/dev/null 2>&1; then
      ok "GitHub CLI: authenticated"
    else
      warn_item "GitHub CLI: not authenticated"
      add_hint "devbox setup github"
    fi
  else
    warn_item "GitHub CLI: gh not on PATH"
  fi

  if (( DEVBOX_CFG_WITHOUT_TAILSCALE == 1 )); then
    ok "Tailscale: skipped (WITHOUT_TAILSCALE=1)"
  elif command -v tailscale >/dev/null 2>&1; then
    local ts_ip=""
    ts_ip="$(tailscale ip -4 2>/dev/null | head -n 1 || true)"
    if [[ -n $ts_ip ]]; then
      ok "Tailscale: connected ($ts_ip)"
    else
      warn_item "Tailscale: installed, not connected"
      add_hint "devbox setup tailscale  # or: sudo tailscale up"
    fi
  else
    warn_item "Tailscale: not installed"
    add_hint "devbox install tailscale"
  fi

  local auth_keys="$HOME/.ssh/authorized_keys"
  if [[ -r $auth_keys ]] && grep -qE '^[[:space:]]*[^#[:space:]]' "$auth_keys"; then
    ok "OpenSSH key: present in ~/.ssh/authorized_keys"
  else
    warn_item "OpenSSH key: none in ~/.ssh/authorized_keys"
    add_hint "devbox setup ssh --key 'ssh-ed25519 ...'"
  fi

  local sshd_key_only="${SSHD_KEY_ONLY_CONF:-/etc/ssh/sshd_config.d/00-devbox-key-only.conf}"
  if [[ -r $sshd_key_only ]] && grep -qiE '^[[:space:]]*PasswordAuthentication[[:space:]]+no' "$sshd_key_only"; then
    ok "SSH password auth: disabled ($sshd_key_only)"
  else
    warn_item "SSH password auth: enabled (key-only drop-in not active)"
  fi
}

check_devbox_state() {
  section "DevBox State"

  local marker="$HOME/.local/state/devbox/installed"
  if [[ -f $marker ]]; then
    ok "Install marker: $marker present"
  else
    warn_item "Install marker: $marker missing"
    add_hint "devbox install all"
  fi

  local -a opted_out=()
  (( DEVBOX_CFG_WITHOUT_AI == 1 )) && opted_out+=("WITHOUT_AI=1")
  (( DEVBOX_CFG_WITHOUT_TAILSCALE == 1 )) && opted_out+=("WITHOUT_TAILSCALE=1")
  (( DEVBOX_CFG_WITHOUT_DOCKER == 1 )) && opted_out+=("WITHOUT_DOCKER=1")
  (( DEVBOX_CFG_WITHOUT_FONTS == 1 )) && opted_out+=("WITHOUT_FONTS=1")
  if (( ${#opted_out[@]} > 0 )); then
    ok "Opted-out components ($DEVBOX_CONFIG_FILE): ${opted_out[*]}"
  else
    ok "Opted-out components: none"
  fi

  if (( DEVBOX_CFG_WITHOUT_AI == 1 )); then
    ok "AI CLIs: skipped (WITHOUT_AI=1)"
  elif (( DEVBOX_CFG_AI_TOOLS_SET == 1 )); then
    local -a selected_ai=() present_ai=() missing_ai=()
    local ai_id ai_state
    mapfile -t selected_ai < <(resolve_effective_ai_tools "$DEVBOX_CFG_WITHOUT_AI" "$DEVBOX_CFG_AI_TOOLS_SET" "$DEVBOX_CFG_AI_TOOLS")
    for ai_id in "${selected_ai[@]}"; do
      ai_state="$(ai_tool_install_state "$ai_id")"
      case "$ai_state" in
        mise:*) present_ai+=("$ai_id (mise ${ai_state#mise:})") ;;
        mise-unused:*) present_ai+=("$ai_id (mise unused ${ai_state#mise-unused:})") ;;
        external:*) present_ai+=("$ai_id") ;;
        *) missing_ai+=("$ai_id") ;;
      esac
    done
    if (( ${#present_ai[@]} > 0 )); then
      ok "AI CLIs installed: ${present_ai[*]}"
    fi
    if (( ${#missing_ai[@]} > 0 )); then
      warn_item "AI CLIs missing from PATH: ${missing_ai[*]}"
      add_hint "devbox install ${missing_ai[*]}"
    fi
  else
    local -a detected_ai=()
    local ai_id ai_state
    for ai_id in "${DEVBOX_AI_TOOLS[@]}"; do
      ai_state="$(ai_tool_install_state "$ai_id")"
      case "$ai_state" in
        mise:*) detected_ai+=("$ai_id (mise ${ai_state#mise:})") ;;
        mise-unused:*) detected_ai+=("$ai_id (mise unused ${ai_state#mise-unused:})") ;;
        external:*) detected_ai+=("$ai_id") ;;
      esac
    done
    if (( ${#detected_ai[@]} > 0 )); then
      ok "AI CLIs installed: ${detected_ai[*]}"
    else
      ok "AI CLIs: default set (run 'devbox install ai' to customize)"
    fi
  fi

  local migration_dir="$DEVBOX_PATH/migrations"
  local migration_state_dir="$HOME/.local/state/devbox/migrations"
  local pending_count=0 total_count=0 migration name
  local -a migrations=()
  if [[ -d $migration_dir ]]; then
    shopt -s nullglob
    migrations=("$migration_dir"/*.sh)
    shopt -u nullglob
    total_count="${#migrations[@]}"
    for migration in "${migrations[@]}"; do
      name="${migration##*/}"
      [[ -e $migration_state_dir/$name ]] || pending_count=$((pending_count + 1))
    done
  fi
  if (( pending_count == 0 )); then
    ok "Migrations: up to date ($total_count total)"
  else
    warn_item "Migrations: $pending_count pending (of $total_count)"
    add_hint "devbox update"
  fi

  local -a orphan_ai_paths=()
  mapfile -t orphan_ai_paths < <(collect_orphan_ai_paths)
  if (( ${#orphan_ai_paths[@]} > 0 )); then
    warn_item "Leftover AI CLI folders found (${#orphan_ai_paths[@]} paths): ${orphan_ai_paths[*]}"
    add_hint "devbox clean --orphans"
  fi
}

load_devbox_config
mise_inventory_load

printf '%sDevBox Doctor%s\n' "$_c_bold" "$_c_reset"
check_system_and_services
check_shell_and_multiplexer
check_onboarding
check_devbox_state

printf '\nSummary: %d errors, %d warnings\n' "$errors" "$warnings"
if (( ${#hints[@]} > 0 )); then
  printf '\nSuggested actions:\n'
  for hint in "${hints[@]}"; do
    printf '  %s\n' "$hint"
  done
fi

if (( errors > 0 )); then
  exit 1
fi
exit 0
