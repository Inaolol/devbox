#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME

# Bootstrap safety: refuses root and unsafe DEVBOX_DIR values ($HOME, /, non-checkout).
grep -q 'EUID' "$ROOT/bootstrap.sh"
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  mkdir -p "$work/target"
  touch "$work/target/keepme"
  if DEVBOX_DIR="$work/target" bash "$ROOT/bootstrap.sh" >/dev/null 2>&1; then
    echo "bootstrap must refuse non-empty non-checkout DEVBOX_DIR" >&2
    exit 1
  fi
  [[ -e $work/target/keepme ]]
  if HOME="$work/home" DEVBOX_DIR="$work/home" bash "$ROOT/bootstrap.sh" >/dev/null 2>&1; then
    echo "bootstrap must refuse DEVBOX_DIR=\$HOME" >&2
    exit 1
  fi
)

# install.sh: flag validation, config persistence across runs, and --dry-run marker guard.
! grep -qi '1password' "$ROOT/install.sh"
! grep -q 'devbox-server".*DEVBOX_UPDATE\|DEVBOX_UPDATE.*devbox-server' "$ROOT/install.sh"
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  mkdir -p "$work/bin" "$work/home/.config/devbox"
  printf 'ID=ubuntu\nVERSION_ID="24.04"\nUBUNTU_CODENAME=noble\nPRETTY_NAME="Ubuntu 24.04"\n' >"$work/os-release"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/sudo"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/tailscale"
  cat >"$work/bin/curl" <<'STUB'
#!/usr/bin/env bash
out=""
while (( $# )); do
  case "$1" in -o) out="$2"; shift 2 ;; *) shift ;; esac
done
[[ -z $out ]] || printf 'stub-key\n' >"$out"
STUB
  chmod +x "$work/bin/sudo" "$work/bin/curl" "$work/bin/tailscale"
  export HOME="$work/home" OS_RELEASE_FILE="$work/os-release" OS_ARCHITECTURE="amd64"

  ! bash "$ROOT/install.sh" --only servieces >/dev/null 2>&1
  set +e
  bash "$ROOT/install.sh" --only >/dev/null 2>&1
  rc=$?
  set -e
  (( rc == 2 ))

  dry_default="$(bash "$ROOT/install.sh" --dry-run 2>/dev/null)"
  grep -q 'Components: base docker tailscale terminal ai configs services' <<<"$dry_default"
  ! grep -q 'apt-get upgrade -y' <<<"$dry_default"
  ! grep -q 'upgrade --global --yes' <<<"$dry_default"
  [[ ! -e $HOME/.local/state/devbox/installed ]]
  [[ ! -e $HOME/.config/devbox/config ]]

  dry_skip="$(bash "$ROOT/install.sh" --dry-run --without-ai --without-tailscale 2>/dev/null)"
  grep -q 'Skipped:    tailscale ai' <<<"$dry_skip"
  [[ ! -e $HOME/.config/devbox/config ]]

  printf 'WITHOUT_AI=1\nWITHOUT_TAILSCALE=1\n' >"$HOME/.config/devbox/config"
  dry_persisted="$(bash "$ROOT/install.sh" --dry-run 2>/dev/null)"
  grep -q 'Skipped:    tailscale ai' <<<"$dry_persisted"
  dry_override="$(bash "$ROOT/install.sh" --dry-run --with-ai --with-tailscale 2>/dev/null)"
  grep -q 'Components: base docker tailscale terminal ai configs services' <<<"$dry_override"

  PATH="$work/bin:$PATH" DEVBOX_INSTALL_LOG_FILE="$work/install.log" \
    bash "$ROOT/install.sh" --only tailscale >/dev/null 2>&1
  [[ -f $HOME/.local/state/devbox/installed ]]
  grep -qx 'WITHOUT_AI=1' "$HOME/.config/devbox/config"
  grep -qx 'WITHOUT_TAILSCALE=0' "$HOME/.config/devbox/config"

  dry_update="$(bash "$ROOT/install.sh" --dry-run 2>/dev/null)"
  grep -q 'DevBox — Update (dry-run)' <<<"$dry_update"
  grep -q 'Skipped:    ai' <<<"$dry_update"
  grep -q '+ sudo apt-get update' <<<"$dry_update"
  grep -q '+ sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade -y' <<<"$dry_update"
  grep -q 'refresh tmux.conf, starship.toml, herdr/config.toml, and devbox/startup.sh' <<<"$dry_update"
  (( $(grep -c 'env MISE_MINIMUM_RELEASE_AGE=0 .* upgrade --global --yes' <<<"$dry_update") == 1 ))

  dry_update_all="$(bash "$ROOT/install.sh" --dry-run --with-ai 2>/dev/null)"
  grep -q '+ sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade -y' <<<"$dry_update_all"
  (( $(grep -c 'env MISE_MINIMUM_RELEASE_AGE=0 .* upgrade --global --yes' <<<"$dry_update_all") == 1 ))

  dry_only_terminal="$(bash "$ROOT/install.sh" --dry-run --only terminal 2>/dev/null)"
  ! grep -q 'apt-get upgrade -y' <<<"$dry_only_terminal"
  (( $(grep -c 'env MISE_MINIMUM_RELEASE_AGE=0 .* upgrade --global --yes' <<<"$dry_only_terminal") == 1 ))

  dry_only_ai="$(bash "$ROOT/install.sh" --dry-run --only ai 2>/dev/null)"
  ! grep -q 'apt-get upgrade -y' <<<"$dry_only_ai"
  (( $(grep -c 'env MISE_MINIMUM_RELEASE_AGE=0 .* upgrade --global --yes' <<<"$dry_only_ai") == 1 ))

  for non_mise_only in base tailscale configs; do
    dry_other="$(bash "$ROOT/install.sh" --dry-run --only "$non_mise_only" 2>/dev/null)"
    ! grep -q 'apt-get upgrade -y' <<<"$dry_other"
    ! grep -q 'upgrade --global --yes' <<<"$dry_other"
  done

  # Granular flags: --without-docker, --without-fonts, --ai-tools, and conflicts.
  dry_custom="$(bash "$ROOT/install.sh" --dry-run --only ai --ai-tools opencode,agy 2>/dev/null)"
  grep -q 'AI tools:   opencode antigravity-cli' <<<"$dry_custom"

  # Run on a fresh HOME so DEVBOX_UPDATE=0.
  rm -f "$HOME/.local/state/devbox/installed" "$HOME/.config/devbox/config"
  dry_no_docker="$(bash "$ROOT/install.sh" --dry-run --without-docker --without-fonts --ai-tools none 2>/dev/null)"
  grep -q 'Skipped:    docker ai' <<<"$dry_no_docker"
  ! grep -q 'download.docker.com' <<<"$dry_no_docker"
  ! grep -q 'download and verify JetBrainsMono Nerd Font' <<<"$dry_no_docker"

  dry_ai_all="$(bash "$ROOT/install.sh" --dry-run --ai-tools all 2>/dev/null)"
  grep -q 'AI tools:   opencode claude-code codex antigravity-cli pi hunk' <<<"$dry_ai_all"

  set +e
  bash "$ROOT/install.sh" --dry-run --ai-tools bogus >/dev/null 2>&1
  rc_bad_ai=$?
  bash "$ROOT/install.sh" --dry-run --without-ai --ai-tools opencode >/dev/null 2>&1
  rc_conflict_1=$?
  bash "$ROOT/install.sh" --dry-run --with-ai --ai-tools none >/dev/null 2>&1
  rc_conflict_2=$?
  set -e
  (( rc_bad_ai == 2 && rc_conflict_1 == 2 && rc_conflict_2 == 2 ))

  # Interactive fresh install via DEVBOX_PROMPT_TTY.
  # Answers: Docker=n, Tailscale=y, AI=y (choose), opencode=y, claude-code=n, codex=n, antigravity-cli=y, pi=n, hunk=n, fonts=n.
  printf 'n\ny\ny\ny\nn\nn\ny\nn\nn\nn\n' >"$work/answers"
  dry_interactive="$(DEVBOX_PROMPT_TTY="$work/answers" bash "$ROOT/install.sh" --dry-run --interactive 2>/dev/null)"
  grep -q 'Components: base tailscale terminal ai configs services' <<<"$dry_interactive"
  grep -q 'AI tools:   opencode antigravity-cli' <<<"$dry_interactive"
  grep -q 'Skipped:    docker' <<<"$dry_interactive"
  ! grep -q 'download and verify JetBrainsMono Nerd Font' <<<"$dry_interactive"
)

# install-base.sh: package list and pam_env.conf warning when PATH exists without mise/shims.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  HOME="$work/home"
  mkdir -p "$HOME"
  export DRY_RUN=0 DEVBOX_INSTALL_LOG_FILE=""
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  eval "$(sed 's|/etc/security/pam_env.conf|$work/pam_env.conf|g' "$ROOT/scripts/install-base.sh")"
  base_packages=()
  log() { :; }
  run() { :; }
  run_step() { :; }
  sudo() { :; }
  install_apt_packages() { base_packages=("$@"); }
  # shellcheck disable=SC2034
  OS_ID=debian
  install_base
  for unwanted in software-properties-common ufw; do
    [[ " ${base_packages[*]} " != *" $unwanted "* ]]
  done
  for wanted in rsync xz-utils; do
    [[ " ${base_packages[*]} " == *" $wanted "* ]]
  done

  printf 'PATH DEFAULT=/usr/bin:/bin\n' >"$work/pam_env.conf"
  pam_warn="$(configure_ssh_command_path 2>&1)"
  grep -q 'mise/shims' <<<"$pam_warn"
  printf 'PATH DEFAULT=/usr/bin:@{HOME}/.local/share/mise/shims\n' >"$work/pam_env.conf"
  [[ -z $(configure_ssh_command_path 2>&1) ]]

  # install_base skips enabling ssh.service when ssh.socket is active and enabled (Ubuntu 24.04).
  : >"$work/ssh.calls"
  systemctl() {
    case "$*" in
      "is-enabled --quiet ssh.socket"|"is-active --quiet ssh.socket") return 0 ;;
      *) return 1 ;;
    esac
  }
  run_step() { printf '%s\n' "$*" >>"$work/ssh.calls"; }
  install_base >/dev/null 2>&1
  ! grep -q 'systemctl enable --now ssh' "$work/ssh.calls"
)

# install-docker.sh: conflict scan, log rotation, and DOCKER-USER warning.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  # shellcheck disable=SC1091
  source "$ROOT/scripts/install-docker.sh"
  # shellcheck disable=SC2034
  OS_ID=debian OS_ARCHITECTURE=amd64 OS_CODENAME=bookworm
  docker_apt_repo_specs | grep -q 'download.docker.com/linux/debian'
  log() { :; }
  run_step() { shift; "$@"; }
  sudo() { printf '%s\n' "$*" >>"$work/sudo.calls"; }
  dpkg-query() { printf '%s\n' "$*" >>"$work/fast.dpkg"; printf 'ii '; }
  remove_conflicting_docker_packages
  (( $(wc -l <"$work/fast.dpkg") == 1 ))
  [[ ! -e $work/sudo.calls ]]

  dpkg-query() {
    printf '%s\n' "$*" >>"$work/scan.dpkg"
    [[ " $* " == *" docker-ce"* ]] && return 1
    printf 'podman-docker\tii  \ndocker.io\tdeinstall\n'
  }
  remove_conflicting_docker_packages
  (( $(wc -l <"$work/scan.dpkg") == 2 ))
  grep -qx 'apt-get remove -y podman-docker' "$work/sudo.calls"

  eval "$(sed 's|/etc/docker/daemon.json|$work/daemon.json|g' "$ROOT/scripts/install-docker.sh")"
  DRY_RUN=1 configure_docker_daemon | grep -q '10m x 5'
  grep -q '"max-size": "10m"' "$ROOT/scripts/install-docker.sh"
  grep -q '"max-file": "5"' "$ROOT/scripts/install-docker.sh"
  # shellcheck disable=SC2034
  APT_REPOS_PREPARED=1 DRY_RUN=1
  install_apt_packages() { :; }
  id() { printf 'docker\n'; }
  docker_out="$(install_docker 2>&1)"
  grep -q 'DOCKER-USER' <<<"$docker_out"

  # install_docker writes daemon.json before apt install and restarts active Docker when newly created.
  (
    : >"$work/docker.order"
    sudo() {
      printf 'sudo:%s\n' "$*" >>"$work/docker.order"
      if [[ $1 == "install" && ${*: -1} == "$work/daemon.json" ]]; then
        : >"$work/daemon.json"
      fi
    }
    install_apt_packages() { printf 'apt:%s\n' "$*" >>"$work/docker.order"; }
    systemctl() { return 0; }
    id() { printf 'docker\n'; }
    rm -f "$work/daemon.json"
    DRY_RUN=0 install_docker >/dev/null 2>&1
    daemon_line="$(grep -n "daemon.json" "$work/docker.order" | head -n 1 | cut -d: -f1)"
    apt_line="$(grep -n "^apt:" "$work/docker.order" | head -n 1 | cut -d: -f1)"
    (( daemon_line < apt_line ))
    grep -qx 'sudo:systemctl restart docker' "$work/docker.order"
  )

  # install_docker handles unset USER safely under set -u.
  (
    unset USER
    : >"$work/sudo.calls"
    id() {
      if [[ $1 == "-un" ]]; then
        printf 'fallbackuser\n'
      else
        printf 'users\n'
      fi
    }
    install_docker >/dev/null 2>&1
    grep -qx 'usermod -aG docker fallbackuser' "$work/sudo.calls"
  )
)

# install-tailscale.sh, install-terminal.sh, install-ai.sh, and install-services.sh.
! grep -q 'tailscale.com/install.sh' "$ROOT/scripts/install-tailscale.sh"
for bloated in clang llvm libyaml-dev luarocks whois man-db; do
  ! grep -qw "$bloated" "$ROOT/scripts/install-terminal.sh"
done
! grep -qE '(^|[[:space:]])gemini([[:space:]]|$)' "$ROOT/scripts/install-ai.sh"
! grep -q 'github:basecamp/basecamp-cli' "$ROOT/scripts/install-ai.sh"
! grep -q 'prefetched' "$ROOT/scripts/install-terminal.sh"
! grep -q 'install_apt_packages gh' "$ROOT/scripts/install-services.sh"
! grep -q -- '--auth-key "' "$ROOT/scripts/install-services.sh"
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  HOME="$work/home"
  REPO_ROOT="$work/dir with spaces"
  mkdir -p "$work/bin" "$HOME/.local/share/fonts/JetBrainsMonoNerdFont" "$REPO_ROOT/bin" "$REPO_ROOT/scripts"
  : >"$HOME/.local/share/fonts/JetBrainsMonoNerdFont/JetBrains.ttf"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"$MISE_CALLS"\n' >"$work/bin/mise"
  printf '#!/usr/bin/env bash\nprintf "devbox:%%s\\n" "$*"\n' >"$REPO_ROOT/bin/devbox"
  cat >"$REPO_ROOT/scripts/devbox-setup" <<'STUB'
#!/usr/bin/env bash
stdin_val=""
[[ -t 0 ]] || IFS= read -r stdin_val || true
printf 'setup:%s|stdin=%s\n' "$*" "$stdin_val" >>"$SETUP_CALLS"
STUB
  chmod +x "$work/bin/mise" "$REPO_ROOT/bin/devbox" "$REPO_ROOT/scripts/devbox-setup"
  export MISE_CALLS="$work/mise.calls" SETUP_CALLS="$work/setup.calls"
  export DRY_RUN=0 DEVBOX_INSTALL_LOG_FILE="" APT_REPOS_PREPARED=1 OS_ID=ubuntu OS_CODENAME=noble OS_ARCHITECTURE=amd64
  # shellcheck disable=SC1091
  source "$ROOT/scripts/lib.sh"
  # shellcheck disable=SC1091
  source "$ROOT/scripts/install-tailscale.sh"
  # shellcheck disable=SC1091
  source "$ROOT/scripts/install-terminal.sh"
  # shellcheck disable=SC1091
  source "$ROOT/scripts/install-ai.sh"
  # shellcheck disable=SC1091
  source "$ROOT/scripts/install-services.sh"

  tailscale_apt_repo_specs | grep -q 'pkgs.tailscale.com/stable/ubuntu'
  terminal_apt_repo_specs | grep -q 'cli.github.com/packages'
  terminal_apt_repo_specs | grep -q 'repo.charm.sh/apt'
  terminal_apt_repo_specs | grep -q 'mise.jdx.dev/deb'
  grep -q 'verify_sha256' "$ROOT/scripts/install-terminal.sh"

  find_mise() { printf '%s/bin/mise' "$work"; }
  install_apt_packages() { :; }

  DEVBOX_UPDATE=0 install_terminal >/dev/null
  grep -q '^use --global --yes neovim herdr' "$MISE_CALLS"
  ! grep -q '^upgrade ' "$MISE_CALLS"
  : >"$MISE_CALLS"
  DEVBOX_UPDATE=1 install_terminal >/dev/null
  grep -q '^use --global --yes neovim herdr' "$MISE_CALLS"
  ! grep -q '^upgrade ' "$MISE_CALLS"

  # install_terminal repairs a dangling ~/.local/bin/fd symlink.
  printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/fdfind"
  chmod +x "$work/bin/fdfind"
  mkdir -p "$HOME/.local/bin"
  ln -s "$work/does-not-exist" "$HOME/.local/bin/fd"
  PATH="$work/bin:$PATH" DEVBOX_UPDATE=0 install_terminal >/dev/null
  [[ -e $HOME/.local/bin/fd && $(readlink "$HOME/.local/bin/fd") == "$work/bin/fdfind" ]]

  : >"$MISE_CALLS"
  DEVBOX_UPDATE=0 install_ai >/dev/null 2>&1
  for s in .agents/skills .claude/skills .codex/skills .gemini/antigravity-cli/skills .pi/agent/skills; do
    [[ -d $HOME/$s ]]
  done
  grep -q '^use --global --yes node opencode claude-code codex antigravity-cli pi aqua:modem-dev/hunk' "$MISE_CALLS"
  ! grep -q '^upgrade ' "$MISE_CALLS"
  : >"$MISE_CALLS"
  ai_out="$(DEVBOX_UPDATE=1 install_ai 2>&1)"
  grep -q 'No API keys are stored' <<<"$ai_out"
  grep -q '^use --global --yes node opencode claude-code codex antigravity-cli pi aqua:modem-dev/hunk' "$MISE_CALLS"
  ! grep -q '^upgrade ' "$MISE_CALLS"
  grep -q "alias mup='MISE_MINIMUM_RELEASE_AGE=0 mise up'" "$ROOT/configs/shell/devbox-server"

  # Subset AI install creates only matching skill dirs and installs only selected tools.
  HOME="$work/home-subset"
  mkdir -p "$HOME"
  : >"$MISE_CALLS"
  DEVBOX_SELECTED_AI_TOOLS="opencode,antigravity-cli" install_ai >/dev/null 2>&1
  [[ -d $HOME/.agents/skills && -d $HOME/.gemini/antigravity-cli/skills ]]
  [[ ! -e $HOME/.claude/skills && ! -e $HOME/.codex/skills && ! -e $HOME/.pi/agent/skills ]]
  grep -qx 'use --global --yes node opencode antigravity-cli' "$MISE_CALLS"

  # WITHOUT_FONTS=1 skips Nerd Font download/install.
  HOME="$work/home-nofonts"
  mkdir -p "$HOME"
  DRY_RUN=1 WITHOUT_FONTS=1 install_nerd_font >"$work/nofonts.out"
  [[ ! -s $work/nofonts.out ]]
  HOME="$work/home"

  out_update="$(DEVBOX_UPDATE=1 install_services 2>&1)"
  [[ "$("$HOME/.local/bin/devbox" ping)" == "devbox:ping" ]]
  "$HOME/.local/bin/devbox-setup" check
  grep -qx 'setup:check|stdin=' "$SETUP_CALLS"
  ! grep -q "Run 'devbox-setup'" <<<"$out_update"

  out_fresh="$(DEVBOX_UPDATE=0 DEVBOX_SETUP_TS_AUTH_KEY="ts-secret" DEVBOX_SETUP_TS_HOST="srv1" install_services 2>&1)"
  grep -q 'setup:tailscale --hostname srv1 --auth-key-stdin|stdin=ts-secret' "$SETUP_CALLS"
  grep -q "Run 'devbox-setup'" <<<"$out_fresh"
)
