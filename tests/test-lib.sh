#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME

# Logging: 0600 log file, output capture, Last output tail on failure, and end/fail markers.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  export DEVBOX_INSTALL_LOG_FILE="$work/logs/install.log"
  export DRY_RUN=0
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  install_start_log
  [[ $(stat -c %a "$work/logs/install.log") == "600" ]]
  run printf '%s\n' 'hidden output' >/dev/null 2>&1
  grep -qx 'hidden output' "$work/logs/install.log"

  set +e
  fail_out="$(run sh -c 'echo boom-detail; exit 3' 2>&1)"
  status=$?
  set -e
  (( status == 3 ))
  grep -q 'Last output:' <<<"$fail_out"
  grep -q 'boom-detail' <<<"$fail_out"

  install_end_log >/dev/null
  grep -q '=== Devbox install started:' "$work/logs/install.log"
  grep -q '=== Devbox install completed:' "$work/logs/install.log"
  install_fail_log 3 "false" 2>/dev/null
  grep -q '=== Devbox install FAILED (exit 3)' "$work/logs/install.log"

  # Rotate install.log once it exceeds 5 MiB while preserving mode 0600.
  truncate -s 5242881 "$work/logs/install.log"
  install_start_log
  [[ -f $work/logs/install.log.1 ]]
  [[ $(stat -c %a "$work/logs/install.log.1") == "600" ]]
  [[ $(stat -c %a "$work/logs/install.log") == "600" ]]
  (( $(stat -c %s "$work/logs/install.log") < 1024 ))
)

# sudo auth: run sudo runs sudo -v before output redirection; require_sudo handles -n, -v, and failure.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  export DEVBOX_INSTALL_LOG_FILE="$work/install.log"
  export DRY_RUN=0
  authenticated=0
  sudo() {
    if [[ $1 == "-v" ]]; then
      authenticated=1
      return 0
    fi
    (( authenticated == 1 )) || return 42
    "$@"
  }
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  run sudo true >/dev/null 2>&1
)
(
  sudo() { [[ $1 == "-n" ]]; }
  export DRY_RUN=0
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  require_sudo
)
(
  calls="$(mktemp)"
  trap 'rm -f "$calls"' EXIT
  sudo() { printf '%s\n' "$1" >>"$calls"; [[ $1 != "-n" ]]; }
  export DRY_RUN=0
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  require_sudo 2>/dev/null
  grep -qx -- "-v" "$calls"
)
(
  sudo() { return 1; }
  export DRY_RUN=0
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  ! require_sudo 2>/dev/null
)
(
  unset USER
  sudo() { [[ $1 != "-n" ]]; }
  id() { printf 'fallbackuser\n'; }
  export DRY_RUN=0
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  sudo_msg="$(require_sudo 2>&1)"
  grep -q 'fallbackuser ALL=(ALL) NOPASSWD:ALL' <<<"$sudo_msg"
  grep -q '/etc/sudoers.d/fallbackuser' <<<"$sudo_msg"
)

# ensure_apt_updated runs apt-get update once until APT_REPOS_DIRTY=1.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  export DRY_RUN=0 DEVBOX_INSTALL_LOG_FILE=""
  updates="$work/updates"
  sudo() { [[ $1 == "apt-get" && $2 == "update" ]] && echo "update" >>"$updates"; return 0; }
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  ensure_apt_updated
  ensure_apt_updated
  (( $(wc -l <"$updates") == 1 ))
  # shellcheck disable=SC2034
  APT_REPOS_DIRTY=1
  ensure_apt_updated
  ensure_apt_updated
  (( $(wc -l <"$updates") == 2 ))
)

# upgrade_apt_packages: reuses ensure_apt_updated, runs noninteractive upgrade, honors DRY_RUN.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  export DRY_RUN=0 DEVBOX_INSTALL_LOG_FILE=""
  calls="$work/sudo.calls"
  sudo() { printf '%s\n' "$*" >>"$calls"; return 0; }
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  upgrade_apt_packages
  install_apt_packages jq
  (( $(grep -cx 'apt-get update' "$calls") == 1 ))
  grep -qx 'DEBIAN_FRONTEND=noninteractive apt-get upgrade -y' "$calls"
  grep -qx 'DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends jq' "$calls"

  : >"$calls"
  # shellcheck disable=SC2034
  DRY_RUN=1 APT_UPDATED=0 APT_REPOS_DIRTY=0
  dry_apt="$(upgrade_apt_packages)"
  grep -q '+ sudo apt-get update' <<<"$dry_apt"
  grep -q '+ sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade -y' <<<"$dry_apt"
  [[ ! -s $calls ]]
)

# upgrade_mise_tools: sets MISE_MINIMUM_RELEASE_AGE=0, runs global upgrade, handles missing mise and DRY_RUN.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  mkdir -p "$work/bin"
  cat >"$work/bin/mise" <<'STUB'
#!/usr/bin/env bash
printf 'age=%s|%s\n' "${MISE_MINIMUM_RELEASE_AGE:-}" "$*" >>"$MISE_CALLS"
STUB
  chmod +x "$work/bin/mise"
  export MISE_CALLS="$work/mise.calls" DRY_RUN=0 DEVBOX_INSTALL_LOG_FILE=""
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"

  find_mise() { printf '%s/bin/mise' "$work"; }
  upgrade_mise_tools
  grep -qx 'age=0|upgrade --global --yes' "$MISE_CALLS"

  : >"$MISE_CALLS"
  DRY_RUN=1
  dry_mise="$(upgrade_mise_tools)"
  grep -q "env MISE_MINIMUM_RELEASE_AGE=0 $work/bin/mise upgrade --global --yes" <<<"$dry_mise"
  [[ ! -s $MISE_CALLS ]]

  DRY_RUN=0
  find_mise() { :; }
  miss_warn="$(upgrade_mise_tools 2>&1)"
  grep -q 'Skipping mise tool upgrades' <<<"$miss_warn"
)

# setup_apt_repos: dry-run, parallel downloads with keyring dedup, and atomic rollback on failure.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  export DRY_RUN=1 DEVBOX_INSTALL_LOG_FILE="" APT_REPOS_DIRTY=0
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  setup_apt_repos \
    "Repo A|https://ex.test/a.gpg|$work/k/a.gpg|$work/s/a.list|deb a" \
    "Repo B|https://ex.test/a.gpg|$work/k/a.gpg|$work/s/b.list|deb b" >"$work/dry.out"
  (( APT_REPOS_DIRTY == 1 ))
  (( $(grep -c '^+ download ' "$work/dry.out") == 1 ))
  (( $(grep -c '^+ write ' "$work/dry.out") == 2 ))
  [[ ! -e $work/s/a.list && ! -e $work/s/b.list ]]

  export DRY_RUN=0 APT_REPOS_DIRTY=0
  curl() {
    local url="" out=""
    while (( $# )); do
      case "$1" in
        -o) out="$2"; shift 2 ;;
        http*) url="$1"; shift ;;
        *) shift ;;
      esac
    done
    [[ $url != *"/fail.gpg" ]] || return 22
    printf '%s\n' "$url" >>"$work/curl.urls"
    printf 'key:%s\n' "$url" >"$out"
  }
  sudo() {
    if [[ $1 == "-n" || $1 == "-v" ]]; then return 0; fi
    if [[ $1 == "install" ]]; then
      shift
      if [[ $1 == "-m" && $2 == "0755" && $3 == "-d" ]]; then
        shift 3; mkdir -p "$@"
      else
        local src="" dest=""
        while (( $# )); do
          case "$1" in
            -o|-g|-m) shift 2 ;;
            *) if [[ -z $src ]]; then src="$1"; else dest="$1"; fi; shift ;;
          esac
        done
        mkdir -p "${dest%/*}"
        cp "$src" "$dest"
      fi
    fi
  }

  setup_apt_repos \
    "Repo One|https://ex.test/one.gpg|$work/k/one.gpg|$work/s/one.list|deb one" \
    "Repo One B|https://ex.test/one.gpg|$work/k/one.gpg|$work/s/oneb.list|deb oneb" \
    "Repo Two|https://ex.test/two.asc|$work/k/two.asc|$work/s/two.list|deb two" >/dev/null
  (( APT_REPOS_DIRTY == 1 ))
  (( $(wc -l <"$work/curl.urls") == 2 ))
  grep -qx 'key:https://ex.test/one.gpg' "$work/k/one.gpg"
  grep -qx 'key:https://ex.test/two.asc' "$work/k/two.asc"
  grep -qx 'deb one' "$work/s/one.list"
  grep -qx 'deb oneb' "$work/s/oneb.list"
  grep -qx 'deb two' "$work/s/two.list"

  APT_REPOS_DIRTY=0
  ! setup_apt_repos \
    "Ok Repo|https://ex.test/ok.gpg|$work/k2/ok.gpg|$work/s2/ok.list|deb ok" \
    "Fail Repo|https://ex.test/fail.gpg|$work/k2/fail.gpg|$work/s2/fail.list|deb fail" >/dev/null 2>&1
  (( APT_REPOS_DIRTY == 0 ))
  [[ ! -e $work/s2/ok.list && ! -e $work/s2/fail.list && ! -e $work/k2/ok.gpg ]]
)

# load_devbox_config / set_devbox_config_flag: ignores comments/invalid values, atomic write, dry-run no-op.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  export DEVBOX_CONFIG_FILE="$work/devbox/config"
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"

  load_devbox_config
  (( DEVBOX_CFG_WITHOUT_AI == 0 && DEVBOX_CFG_WITHOUT_TAILSCALE == 0 ))

  mkdir -p "$work/devbox"
  printf '# comment\nWITHOUT_AI=invalid\nWITHOUT_TAILSCALE=1\n# WITHOUT_AI=1\nUNKNOWN_KEY=1\n' >"$DEVBOX_CONFIG_FILE"
  load_devbox_config
  (( DEVBOX_CFG_WITHOUT_AI == 0 && DEVBOX_CFG_WITHOUT_TAILSCALE == 1 ))

  DRY_RUN=1 set_devbox_config_flag WITHOUT_AI 1
  grep -q 'WITHOUT_AI=invalid' "$DEVBOX_CONFIG_FILE"

  DRY_RUN=0 set_devbox_config_flag WITHOUT_AI 1
  grep -qx 'WITHOUT_AI=1' "$DEVBOX_CONFIG_FILE"
  grep -qx 'WITHOUT_TAILSCALE=1' "$DEVBOX_CONFIG_FILE"
  [[ $(find "$work/devbox" -maxdepth 1 -type f | wc -l) == "1" ]]

  ! set_devbox_config_flag BAD_KEY 1 2>/dev/null
  ! set_devbox_config_flag WITHOUT_AI 2 2>/dev/null

  # AI tool helpers and extended config keys (WITHOUT_DOCKER, WITHOUT_FONTS, AI_TOOLS).
  [[ $(canonical_ai_tool claude) == "claude-code" ]]
  [[ $(canonical_ai_tool agy) == "antigravity-cli" ]]
  [[ $(canonical_ai_tool antigravity) == "antigravity-cli" ]]
  ! canonical_ai_tool unknown-ai 2>/dev/null
  [[ $(normalize_ai_tools_csv "agy, opencode, claude, opencode") == "opencode,claude-code,antigravity-cli" ]]
  [[ -z $(normalize_ai_tools_csv "none") ]]
  [[ $(normalize_ai_tools_csv "all") == "opencode,claude-code,codex,antigravity-cli,pi,hunk" ]]
  ! normalize_ai_tools_csv "opencode,nope" 2>/dev/null
  ! normalize_ai_tools_csv "none,opencode" 2>/dev/null

  rm -f "$DEVBOX_CONFIG_FILE"
  set_devbox_config_flag WITHOUT_DOCKER 1
  set_devbox_config_flag WITHOUT_FONTS 1
  set_devbox_ai_tools "agy, opencode"
  load_devbox_config
  (( DEVBOX_CFG_WITHOUT_DOCKER == 1 && DEVBOX_CFG_WITHOUT_FONTS == 1 && DEVBOX_CFG_WITHOUT_AI == 0 && DEVBOX_CFG_AI_TOOLS_SET == 1 ))
  [[ $DEVBOX_CFG_AI_TOOLS == "opencode,antigravity-cli" ]]

  add_devbox_ai_tools codex
  load_devbox_config
  [[ $DEVBOX_CFG_AI_TOOLS == "opencode,codex,antigravity-cli" ]]

  remove_devbox_ai_tools opencode antigravity-cli
  load_devbox_config
  [[ $DEVBOX_CFG_AI_TOOLS == "codex" ]]
  (( DEVBOX_CFG_WITHOUT_AI == 0 ))

  remove_devbox_ai_tools codex
  load_devbox_config
  [[ -z $DEVBOX_CFG_AI_TOOLS ]]
  (( DEVBOX_CFG_AI_TOOLS_SET == 1 && DEVBOX_CFG_WITHOUT_AI == 1 ))

  # Corrupt AI_TOOLS line is ignored cleanly without breaking config load.
  printf 'WITHOUT_AI=0\nAI_TOOLS=opencode,bogus\n' >"$DEVBOX_CONFIG_FILE"
  load_devbox_config
  (( DEVBOX_CFG_AI_TOOLS_SET == 0 && DEVBOX_CFG_WITHOUT_AI == 0 ))

  # mise_config_has_tool checks [tools] entries including quoted keys.
  mkdir -p "$work/mise"
  printf '[tools]\nopencode = "latest"\n"aqua:modem-dev/hunk" = "latest"\n\n[settings]\ncodex = "ignored"\n' >"$work/mise/config.toml"
  MISE_GLOBAL_CONFIG_FILE="$work/mise/config.toml" mise_config_has_tool opencode
  MISE_GLOBAL_CONFIG_FILE="$work/mise/config.toml" mise_config_has_tool hunk
  ! MISE_GLOBAL_CONFIG_FILE="$work/mise/config.toml" mise_config_has_tool codex

  # safe_rm_user_path refuses dangerous paths and dry-run leaves targets intact.
  HOME="$work/safe-home"
  mkdir -p "$HOME/.config/codex" "$HOME/.local/share" "$HOME/.local/state" "$HOME/.cache" "$HOME/.gemini" "$HOME/.ssh"
  for bad in "" "/" "$HOME" "$HOME/" "$HOME/.config" "$HOME/.local" "$HOME/.local/share" "$HOME/.local/state" "$HOME/.cache" "$HOME/.gemini" "$HOME/.ssh" "$HOME/.config/../escape" "/tmp/outside"; do
    if safe_rm_user_path "$bad" 2>/dev/null; then
      echo "safe_rm_user_path must refuse: $bad" >&2
      exit 1
    fi
  done
  DRY_RUN=1 safe_rm_user_path "$HOME/.config/codex" | grep -q '\[dry-run\] would remove'
  [[ -d $HOME/.config/codex ]]
  DRY_RUN=0 safe_rm_user_path "$HOME/.config/codex"
  [[ ! -e $HOME/.config/codex ]]

  # safe_rm_system_path refuses non-allowlisted paths.
  DEVBOX_SYS_ROOT="$work/sysroot"
  mkdir -p "$DEVBOX_SYS_ROOT/etc/docker"
  : >"$DEVBOX_SYS_ROOT/etc/docker/other.conf"
  ! safe_rm_system_path "$DEVBOX_SYS_ROOT/etc/docker/other.conf" 2>/dev/null
  [[ -e $DEVBOX_SYS_ROOT/etc/docker/other.conf ]]

  # mise-aware AI tool detection: stale shims, aliases, mise-unused, and external binaries.
  (
    mwork="$(mktemp -d)"
    trap 'rm -rf "$mwork"' EXIT
    HOME="$mwork/home"
    mkdir -p "$HOME/.config/mise" "$HOME/.local/share/mise/shims" "$mwork/bin" "$mwork/ext" "$mwork/sysbin"
    for util in bash awk rm; do
      ln -snf "$(command -v "$util")" "$mwork/sysbin/$util"
    done
    printf '[tools]\nclaude-code = "latest"\nagy = "latest"\n' >"$HOME/.config/mise/config.toml"
    printf '#!/usr/bin/env bash\nexit 1\n' >"$HOME/.local/share/mise/shims/claude"
    printf '#!/usr/bin/env bash\nexit 0\n' >"$mwork/ext/opencode"
    cat >"$mwork/bin/mise" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *" ls --global --installed --no-header")
    printf 'agy    1.6.6    ~/.config/mise/config.toml  latest\n'
    ;;
  *" ls --installed --no-header")
    printf 'agy    1.6.6    ~/.config/mise/config.toml  latest\n'
    printf 'codex  0.180.0\n'
    ;;
esac
STUB
    chmod +x "$HOME/.local/share/mise/shims/claude" "$mwork/ext/opencode" "$mwork/bin/mise"
    export HOME MISE_GLOBAL_CONFIG_FILE="$HOME/.config/mise/config.toml"
    export PATH="$HOME/.local/share/mise/shims:$mwork/ext:$mwork/sysbin"
    find_mise() { printf '%s/bin/mise' "$mwork"; }

    mise_inventory_reset
    [[ $(ai_tool_install_state claude-code) == "missing" ]]
    ! ai_tool_installed claude-code
    [[ $(ai_tool_install_state antigravity-cli) == "mise:1.6.6" ]]
    ai_tool_installed antigravity-cli
    [[ $(mise_matching_specs_for_tool antigravity-cli) == "agy" ]]
    [[ $(ai_tool_install_state codex) == "mise-unused:0.180.0" ]]
    ai_tool_installed codex
    [[ $(ai_tool_install_state opencode) == "external:$mwork/ext/opencode" ]]
    ai_tool_installed opencode
    [[ $(ai_tool_install_state pi) == "none" ]]
    ! ai_tool_installed pi
  )
)

# OS detection tests (independent of host).
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  export OS_ARCHITECTURE=amd64

  printf 'ID=ubuntu\nVERSION_ID="24.04"\nUBUNTU_CODENAME=noble\nPRETTY_NAME="Ubuntu 24.04 LTS"\n' >"$work/ubuntu"
  OS_RELEASE_FILE="$work/ubuntu" detect_supported_os
  [[ $OS_ID == "ubuntu" && $OS_CODENAME == "noble" ]]

  printf 'ID=debian\nVERSION_ID="12"\nVERSION_CODENAME=bookworm\nPRETTY_NAME="Debian 12"\n' >"$work/debian12"
  OS_RELEASE_FILE="$work/debian12" detect_supported_os
  [[ $OS_ID == "debian" && $OS_CODENAME == "bookworm" ]]

  printf 'ID=debian\nVERSION_ID="13"\nVERSION_CODENAME=trixie\nPRETTY_NAME="Debian 13"\n' >"$work/debian13"
  OS_RELEASE_FILE="$work/debian13" detect_supported_os
  [[ $OS_ID == "debian" && $OS_CODENAME == "trixie" ]]

  for bad_case in "i386:$work/debian13" "amd64:$work/debian11" "amd64:$work/opensuse"; do
    printf 'ID=debian\nVERSION_ID="11"\nVERSION_CODENAME=bullseye\n' >"$work/debian11"
    printf 'ID=opensuse-leap\nVERSION_ID="15.6"\nVERSION_CODENAME=leap\n' >"$work/opensuse"
    OS_ARCHITECTURE="${bad_case%%:*}"
    if OS_RELEASE_FILE="${bad_case#*:}" detect_supported_os 2>/dev/null; then
      echo "detect_supported_os must reject ${bad_case}" >&2
      exit 1
    fi
  done
)
