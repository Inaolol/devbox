#!/usr/bin/env bash
set -Eeuo pipefail

log() { printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\n\033[1;33mWARNING:\033[0m %s\n' "$*" >&2; }

step_header() {
  local current="$1" total="$2" title="$3"
  printf '\n\033[1;34m[%d/%d]\033[0m \033[1m%s\033[0m\n' "$current" "$total" "$title"
}

DEVBOX_TEMP_DIRS=()
APT_UPDATED=0
APT_REPOS_DIRTY=0
DEVBOX_CONFIG_FILE="${DEVBOX_CONFIG_FILE:-$HOME/.config/devbox/config}"
DEVBOX_INSTALL_LOG_MAX_BYTES=5242880

_DEVBOX_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -r $_DEVBOX_LIB_DIR/ai-tools.sh ]]; then
  # shellcheck source=scripts/ai-tools.sh
  source "$_DEVBOX_LIB_DIR/ai-tools.sh"
fi

has_tty() {
  ( : </dev/tty ) 2>/dev/null
}

register_temp_dir() {
  DEVBOX_TEMP_DIRS+=("$1")
}

cleanup_temp_dirs() {
  local path
  for path in "${DEVBOX_TEMP_DIRS[@]}"; do
    [[ -n $path ]] && rm -rf "$path"
  done
  DEVBOX_TEMP_DIRS=()
}

run_step() {
  local label="$1"
  shift

  if (( ${DRY_RUN:-0} == 1 )); then
    printf '+ '
    printf '%q ' "$@"
    printf '\n'
    return 0
  fi

  local log_file="${DEVBOX_INSTALL_LOG_FILE:-}"
  if [[ -z $log_file ]]; then
    "$@"
    return $?
  fi

  if [[ $1 == "sudo" ]]; then
    # sudo's password prompt must stay on the terminal: everything after this
    # point is redirected into the install log, where a prompt would hang unseen.
    sudo -n true 2>/dev/null || sudo -v
  fi

  if [[ ! -f $log_file ]]; then
    if [[ $log_file == */* && -n ${log_file%/*} ]]; then
      mkdir -p "${log_file%/*}"
    fi
    # The log captures command output that may be sensitive; keep it
    # readable by the owning user only.
    ( umask 077; : >"$log_file" )
    chmod 600 "$log_file"
  fi

  local cmd_line=""
  printf -v cmd_line '%q ' "$@"
  cmd_line="${cmd_line% }"

  local log_offset status spinner_pid="" start_secs elapsed stream
  local old_int_trap old_term_trap
  log_offset="$(stat -c %s "$log_file")"
  start_secs=$SECONDS
  printf '\n$ %s\n' "$cmd_line" >>"$log_file"

  if [[ -t 2 ]]; then
    spinner "$label" &
    spinner_pid=$!
    old_int_trap="$(trap -p INT || true)"
    old_term_trap="$(trap -p TERM || true)"
    trap 'kill "$spinner_pid" 2>/dev/null || true; wait "$spinner_pid" 2>/dev/null || true; printf "\r\033[2K" >&2; exit 130' INT
    trap 'kill "$spinner_pid" 2>/dev/null || true; wait "$spinner_pid" 2>/dev/null || true; printf "\r\033[2K" >&2; exit 143' TERM
  fi

  if "$@" >>"$log_file" 2>&1; then
    status=0
  else
    status=$?
  fi

  if [[ -n $spinner_pid ]]; then
    kill "$spinner_pid" 2>/dev/null || true
    wait "$spinner_pid" 2>/dev/null || true
    printf '\r\033[2K' >&2
    if [[ -n $old_int_trap ]]; then eval "$old_int_trap"; else trap - INT; fi
    if [[ -n $old_term_trap ]]; then eval "$old_term_trap"; else trap - TERM; fi
  fi

  elapsed=$((SECONDS - start_secs))
  stream=1
  [[ -t 2 ]] && stream=2
  if (( status == 0 )); then
    printf '\033[1;32m  ✓\033[0m %s \033[90m(%ss)\033[0m\n' "$label" "$elapsed" >&"$stream"
  else
    printf '\033[1;31m  ✗\033[0m %s \033[90m(%ss)\033[0m\n' "$label" "$elapsed" >&"$stream"
    printf '\033[1;31m  Last output:\033[0m\n' >&"$stream"
    tail -c +$((log_offset + 1)) "$log_file" | tail -n 20 | sed 's/^/  /' >&"$stream"
  fi

  return "$status"
}

run() {
  run_step "$*" "$@"
}

spinner() {
  local label="$1"
  local -a frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  local i=0
  while :; do
    printf '\r\033[90m%s\033[0m %s' "${frames[i % 10]}" "$label" >&2
    i=$((i + 1))
    sleep 0.1
  done
}

install_start_log() {
  local log_file="${DEVBOX_INSTALL_LOG_FILE:-}"
  [[ -n $log_file ]] || return 0
  if [[ $log_file == */* && -n ${log_file%/*} ]]; then
    mkdir -p "${log_file%/*}"
  fi
  if [[ -f $log_file ]]; then
    local log_size
    log_size="$(stat -c %s "$log_file" 2>/dev/null || printf '0')"
    if [[ $log_size =~ ^[0-9]+$ ]] && (( log_size > DEVBOX_INSTALL_LOG_MAX_BYTES )); then
      mv -f "$log_file" "${log_file}.1"
      chmod 600 "${log_file}.1"
    fi
  fi
  ( umask 077; : >>"$log_file" )
  chmod 600 "$log_file"
  local start_time
  printf -v start_time '%(%Y-%m-%d %H:%M:%S)T' -1
  DEVBOX_START_EPOCH="$EPOCHSECONDS"
  printf '\n=== Devbox install started: %s ===\n' "$start_time" >>"$log_file"
}

install_end_log() {
  local log_file="${DEVBOX_INSTALL_LOG_FILE:-}"
  [[ -n $log_file ]] || return 0
  local end_time end_epoch duration mins secs
  printf -v end_time '%(%Y-%m-%d %H:%M:%S)T' -1
  end_epoch="$EPOCHSECONDS"
  duration=$((end_epoch - ${DEVBOX_START_EPOCH:-end_epoch}))
  mins=$((duration / 60))
  secs=$((duration % 60))
  printf '=== Devbox install completed: %s (%dm %ss) ===\n' "$end_time" "$mins" "$secs" >>"$log_file"
  log "Full install log: $log_file"
}

install_fail_log() {
  local log_file="${DEVBOX_INSTALL_LOG_FILE:-}"
  [[ -n $log_file ]] || return 0
  local status="${1:-unknown}" command="${2:-}" fail_time
  printf -v fail_time '%(%Y-%m-%d %H:%M:%S)T' -1
  printf '=== Devbox install FAILED (exit %s) at %s ===\n' "$status" "$fail_time" >>"$log_file"
  [[ -z $command ]] || printf 'Failed command: %s\n' "$command" >>"$log_file"
  printf '\n\033[1;31mERROR:\033[0m Installation failed (exit %s). See full install log: %s\n' "$status" "$log_file" >&2
}

require_non_root() {
  if (( EUID == 0 )); then
    echo "Run this installer as your normal user, not root. It uses sudo when needed." >&2
    exit 1
  fi
}

require_sudo() {
  (( ${DRY_RUN:-0} == 1 )) && return 0
  if sudo -n true 2>/dev/null; then
    return 0
  fi
  local current_user="${USER:-$(id -un)}"
  cat >&2 <<MSG

DevBox needs sudo for system packages. An SSH key only skips the SSH login
password; sudo still needs this account's password, which you will be asked
for once now. If this account has no password, sudo can never succeed: set
one with 'passwd', or (as root) allow passwordless sudo with
'echo "$current_user ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/$current_user && chmod 440 /etc/sudoers.d/$current_user'.
MSG
  sudo -v || {
    echo "Could not authenticate with sudo. Fix sudo access as described above, then rerun." >&2
    return 1
  }
}

detect_supported_os() {
  local os_release_file="${OS_RELEASE_FILE:-/etc/os-release}"
  [[ -r $os_release_file ]] || { echo "Cannot identify this operating system." >&2; return 1; }

  local ID="" VERSION_ID="" VERSION_CODENAME="" UBUNTU_CODENAME="" PRETTY_NAME=""
  # shellcheck disable=SC1090
  source "$os_release_file"

  case "${ID:-}" in
    ubuntu)
      OS_ID="ubuntu"
      OS_CODENAME="${UBUNTU_CODENAME:-${VERSION_CODENAME:-}}"
      ;;
    debian)
      OS_ID="debian"
      OS_CODENAME="${VERSION_CODENAME:-}"
      ;;
    *)
      echo "Supported systems are Ubuntu Server and Debian. Detected: ${ID:-unknown}" >&2
      return 1
      ;;
  esac

  if [[ -z $OS_CODENAME ]]; then
    echo "Could not determine the ${OS_ID} release codename." >&2
    return 1
  fi

  OS_VERSION_ID="${VERSION_ID:-unknown}"
  OS_PRETTY_NAME="${PRETTY_NAME:-$OS_ID $OS_VERSION_ID}"
  OS_ARCHITECTURE="${OS_ARCHITECTURE:-$(dpkg --print-architecture)}"

  local major_version="${OS_VERSION_ID%%.*}"
  if [[ $major_version =~ ^[0-9]+$ ]]; then
    if [[ $OS_ID == "ubuntu" ]] && (( major_version < 24 )); then
      echo "Ubuntu 24.04 or newer is required. Detected: $OS_PRETTY_NAME" >&2
      return 1
    fi
    if [[ $OS_ID == "debian" ]] && (( major_version < 12 )); then
      echo "Debian 12 or newer is required. Detected: $OS_PRETTY_NAME" >&2
      return 1
    fi
  fi

  case "$OS_ARCHITECTURE" in
    amd64|arm64) ;;
    *)
      echo "Supported architectures are amd64 and arm64. Detected: $OS_ARCHITECTURE" >&2
      return 1
      ;;
  esac

  export OS_ID OS_CODENAME OS_VERSION_ID OS_PRETTY_NAME OS_ARCHITECTURE
}

backup_path() {
  local path="$1"
  if [[ -e $path || -L $path ]]; then
    local ts backup
    printf -v ts '%(%Y%m%d%H%M%S)T' -1
    backup="${path}.backup.${ts}"
    run mv "$path" "$backup"
    log "Backed up $path to $backup"
  fi
}

ensure_apt_updated() {
  if (( APT_UPDATED == 0 || APT_REPOS_DIRTY == 1 )); then
    run_step "Updating package lists" sudo apt-get update
    APT_UPDATED=1
    APT_REPOS_DIRTY=0
  fi
}

install_apt_packages() {
  ensure_apt_updated
  run_step "Installing APT packages ($#): $*" \
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$@"
}

upgrade_apt_packages() {
  ensure_apt_updated
  run_step "Upgrading system APT packages" \
    sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade -y
}

ensure_apt_keyring() {
  local label="$1" url="$2" dest="$3"
  [[ -s $dest ]] && return 0

  if (( ${DRY_RUN:-0} == 1 )); then
    echo "+ download $url to $dest"
    APT_REPOS_DIRTY=1
    return 0
  fi

  local dest_dir tmp
  dest_dir="${dest%/*}"
  [[ -d $dest_dir ]] || sudo install -m 0755 -d "$dest_dir"

  tmp="$(mktemp)"
  register_temp_dir "$tmp"
  run_step "$label" curl -fsSL --proto '=https' --tlsv1.2 --retry 3 --max-time 30 "$url" -o "$tmp"
  sudo install -o root -g root -m 0644 "$tmp" "$dest"
  rm -f "$tmp"
  APT_REPOS_DIRTY=1
}

_fetch_keyring_urls() {
  local tmp_dir="$1"
  shift
  local i=0 url pid failed=0
  local -a pids=()

  for url in "$@"; do
    printf 'Queuing %s\n' "$url"
    curl -fsSL --proto '=https' --tlsv1.2 --retry 3 --max-time 30 "$url" -o "$tmp_dir/$i.key" &
    pids+=("$!")
    i=$((i + 1))
  done

  for pid in "${pids[@]}"; do
    wait "$pid" || failed=1
  done
  return "$failed"
}

_install_fetched_keyrings() {
  local tmp_dir="$1"
  shift
  local i=0 dest dest_dir
  local -a missing_dirs=()
  local -A seen_dirs=()

  for dest in "$@"; do
    dest_dir="${dest%/*}"
    if [[ ! -d $dest_dir && -z ${seen_dirs[$dest_dir]:-} ]]; then
      missing_dirs+=("$dest_dir")
      seen_dirs[$dest_dir]=1
    fi
  done

  if (( ${#missing_dirs[@]} > 0 )); then
    sudo install -m 0755 -d "${missing_dirs[@]}"
  fi

  for dest in "$@"; do
    sudo install -o root -g root -m 0644 "$tmp_dir/$i.key" "$dest"
    i=$((i + 1))
  done
}

setup_apt_repos() {
  (( $# > 0 )) || return 0
  local spec label keyring_url keyring_dest source_dest source_line
  local -a missing_urls=() missing_dests=()
  local -A seen_dests=()

  for spec in "$@"; do
    IFS='|' read -r label keyring_url keyring_dest source_dest source_line <<<"$spec"
    if [[ ! -s $keyring_dest && -z ${seen_dests[$keyring_dest]:-} ]]; then
      missing_urls+=("$keyring_url")
      missing_dests+=("$keyring_dest")
      seen_dests[$keyring_dest]=1
    fi
  done

  if (( ${DRY_RUN:-0} == 1 )); then
    local i
    for i in "${!missing_urls[@]}"; do
      echo "+ download ${missing_urls[$i]} to ${missing_dests[$i]}"
      APT_REPOS_DIRTY=1
    done
    for spec in "$@"; do
      IFS='|' read -r label _ _ source_dest source_line <<<"$spec"
      ensure_apt_source "$label" "$source_dest" "$source_line"
    done
    return 0
  fi

  local count="${#missing_urls[@]}"
  if (( count > 0 )); then
    local tmp_dir
    tmp_dir="$(mktemp -d)"
    register_temp_dir "$tmp_dir"

    if ! run_step "Downloading $count APT keyrings" _fetch_keyring_urls "$tmp_dir" "${missing_urls[@]}"; then
      rm -rf "$tmp_dir"
      return 1
    fi

    # Pre-authenticate sudo before run_step redirects output to the install log.
    sudo -n true 2>/dev/null || sudo -v
    if ! run_step "Installing APT keyrings" _install_fetched_keyrings "$tmp_dir" "${missing_dests[@]}"; then
      rm -rf "$tmp_dir"
      return 1
    fi
    rm -rf "$tmp_dir"
    APT_REPOS_DIRTY=1
  fi

  for spec in "$@"; do
    IFS='|' read -r label _ _ source_dest source_line <<<"$spec"
    ensure_apt_source "$label" "$source_dest" "$source_line"
  done
}

ensure_apt_source() {
  local label="$1" dest="$2" line="$3"
  if [[ -f $dest ]] && printf '%s\n' "$line" | cmp -s - "$dest"; then
    return 0
  fi

  if (( ${DRY_RUN:-0} == 1 )); then
    echo "+ write $dest"
    APT_REPOS_DIRTY=1
    return 0
  fi

  local tmp
  tmp="$(mktemp)"
  register_temp_dir "$tmp"
  printf '%s\n' "$line" >"$tmp"
  run_step "$label" sudo install -o root -g root -m 0644 "$tmp" "$dest"
  rm -f "$tmp"
  APT_REPOS_DIRTY=1
}

find_mise() {
  local candidate
  for candidate in /usr/bin/mise "$HOME/.local/bin/mise"; do
    if [[ -x $candidate ]]; then
      printf '%s' "$candidate"
      return 0
    fi
  done
  if command -v mise; then
    return 0
  fi
  if (( ${DRY_RUN:-0} == 1 )); then
    printf '/usr/bin/mise'
  fi
  return 0
}

upgrade_mise_tools() {
  local mise_bin
  mise_bin="$(find_mise)"
  if [[ -z $mise_bin ]]; then
    warn "mise was not found. Skipping mise tool upgrades."
    return 0
  fi
  # Bypass mise's release-age cooldown on homelab updates, matching the `mup` alias.
  run_step "Upgrading global mise tools" \
    env MISE_MINIMUM_RELEASE_AGE=0 "$mise_bin" upgrade --global --yes
}

verify_sha256() {
  local expected="$1" file="$2"
  printf '%s  %s\n' "$expected" "$file" | sha256sum -c -
}

load_devbox_config() {
  DEVBOX_CFG_WITHOUT_AI=0
  DEVBOX_CFG_WITHOUT_TAILSCALE=0
  DEVBOX_CFG_WITHOUT_DOCKER=0
  DEVBOX_CFG_WITHOUT_FONTS=0
  DEVBOX_CFG_AI_TOOLS=""
  DEVBOX_CFG_AI_TOOLS_SET=0

  local cfg="${DEVBOX_CONFIG_FILE:-$HOME/.config/devbox/config}"
  [[ -r $cfg ]] || return 0

  local key val normalized
  while IFS='=' read -r key val || [[ -n $key || -n ${val:-} ]]; do
    key="${key#"${key%%[![:space:]]*}"}"
    key="${key%"${key##*[![:space:]]}"}"
    if [[ -z $key || $key == \#* ]]; then
      continue
    fi
    val="${val:-}"
    val="${val#"${val%%[![:space:]]*}"}"
    val="${val%"${val##*[![:space:]]}"}"
    case "$key" in
      WITHOUT_AI)
        if [[ $val == "0" || $val == "1" ]]; then
          DEVBOX_CFG_WITHOUT_AI="$val"
        fi
        ;;
      WITHOUT_TAILSCALE)
        if [[ $val == "0" || $val == "1" ]]; then
          DEVBOX_CFG_WITHOUT_TAILSCALE="$val"
        fi
        ;;
      WITHOUT_DOCKER)
        if [[ $val == "0" || $val == "1" ]]; then
          DEVBOX_CFG_WITHOUT_DOCKER="$val"
        fi
        ;;
      WITHOUT_FONTS)
        if [[ $val == "0" || $val == "1" ]]; then
          DEVBOX_CFG_WITHOUT_FONTS="$val"
        fi
        ;;
      AI_TOOLS)
        if [[ -z $val ]]; then
          DEVBOX_CFG_AI_TOOLS=""
          DEVBOX_CFG_AI_TOOLS_SET=1
        elif normalized="$(normalize_ai_tools_csv "$val" 2>/dev/null)"; then
          DEVBOX_CFG_AI_TOOLS="$normalized"
          DEVBOX_CFG_AI_TOOLS_SET=1
        fi
        ;;
    esac
  done <"$cfg"
}

save_devbox_config() {
  (( ${DRY_RUN:-0} == 0 )) || return 0

  local cfg="${DEVBOX_CONFIG_FILE:-$HOME/.config/devbox/config}"
  local cfg_dir tmp
  cfg_dir="${cfg%/*}"
  if [[ $cfg == */* && -n $cfg_dir ]]; then
    mkdir -p "$cfg_dir"
  fi
  tmp="$(mktemp "${cfg}.XXXXXX")"
  if ! {
    printf 'WITHOUT_AI=%s\nWITHOUT_TAILSCALE=%s\nWITHOUT_DOCKER=%s\nWITHOUT_FONTS=%s\n' \
      "$DEVBOX_CFG_WITHOUT_AI" "$DEVBOX_CFG_WITHOUT_TAILSCALE" \
      "$DEVBOX_CFG_WITHOUT_DOCKER" "$DEVBOX_CFG_WITHOUT_FONTS"
    if (( DEVBOX_CFG_AI_TOOLS_SET == 1 )); then
      printf 'AI_TOOLS=%s\n' "$DEVBOX_CFG_AI_TOOLS"
    fi
  } >"$tmp"; then
    rm -f "$tmp"
    return 1
  fi
  mv -f "$tmp" "$cfg"
}

set_devbox_config_flag() {
  local key="${1:-}" val="${2:-}"
  case "$key" in
    WITHOUT_AI|WITHOUT_TAILSCALE|WITHOUT_DOCKER|WITHOUT_FONTS) ;;
    *)
      echo "Unknown devbox config key: $key" >&2
      return 1
      ;;
  esac
  if [[ $val != "0" && $val != "1" ]]; then
    echo "Invalid value for $key: $val (expected 0 or 1)" >&2
    return 1
  fi

  load_devbox_config
  case "$key" in
    WITHOUT_AI) DEVBOX_CFG_WITHOUT_AI="$val" ;;
    WITHOUT_TAILSCALE) DEVBOX_CFG_WITHOUT_TAILSCALE="$val" ;;
    WITHOUT_DOCKER) DEVBOX_CFG_WITHOUT_DOCKER="$val" ;;
    WITHOUT_FONTS) DEVBOX_CFG_WITHOUT_FONTS="$val" ;;
  esac

  save_devbox_config
}

set_devbox_ai_tools() {
  local raw="${1:-}" normalized=""
  if [[ -n $raw ]]; then
    normalized="$(normalize_ai_tools_csv "$raw")" || return 1
  fi

  load_devbox_config
  DEVBOX_CFG_AI_TOOLS="$normalized"
  DEVBOX_CFG_AI_TOOLS_SET=1
  if [[ -z $normalized ]]; then
    DEVBOX_CFG_WITHOUT_AI=1
  else
    DEVBOX_CFG_WITHOUT_AI=0
  fi
  save_devbox_config
}

add_devbox_ai_tools() {
  load_devbox_config
  local -a current=()
  local -A merged=()
  mapfile -t current < <(resolve_effective_ai_tools "$DEVBOX_CFG_WITHOUT_AI" "$DEVBOX_CFG_AI_TOOLS_SET" "$DEVBOX_CFG_AI_TOOLS")

  local item id
  for item in "${current[@]}"; do
    [[ -n $item ]] && merged[$item]=1
  done
  for item in "$@"; do
    id="$(canonical_ai_tool "$item")" || return 1
    merged[$id]=1
  done

  local joined="" tool
  for tool in "${DEVBOX_AI_TOOLS[@]}"; do
    if [[ -n ${merged[$tool]:-} ]]; then
      if [[ -z $joined ]]; then
        joined="$tool"
      else
        joined="${joined},${tool}"
      fi
    fi
  done
  set_devbox_ai_tools "$joined"
}

remove_devbox_ai_tools() {
  load_devbox_config
  local -a current=()
  local -A keep=()
  mapfile -t current < <(resolve_effective_ai_tools "$DEVBOX_CFG_WITHOUT_AI" "$DEVBOX_CFG_AI_TOOLS_SET" "$DEVBOX_CFG_AI_TOOLS")

  local item id
  for item in "${current[@]}"; do
    [[ -n $item ]] && keep[$item]=1
  done
  for item in "$@"; do
    id="$(canonical_ai_tool "$item")" || return 1
    unset 'keep[$id]'
  done

  local joined="" tool
  for tool in "${DEVBOX_AI_TOOLS[@]}"; do
    if [[ -n ${keep[$tool]:-} ]]; then
      if [[ -z $joined ]]; then
        joined="$tool"
      else
        joined="${joined},${tool}"
      fi
    fi
  done
  set_devbox_ai_tools "$joined"
}
