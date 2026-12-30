#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME

# devbox-setup: arg validation, TS_AUTHKEY env passing, multi-line SSH key rejection, startup toggles.
if grep -qF -- '--auth-key=$auth_key' "$ROOT/scripts/devbox-setup"; then
  echo "Tailscale auth key must not be passed as a command argument" >&2
  exit 1
fi
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  HOME="$work/home"
  mkdir -p "$work/bin" "$HOME"
  cat >"$work/bin/sudo" <<'STUB'
#!/usr/bin/env bash
[[ $1 == "env" ]] && { shift; env "$@"; } || "$@"
STUB
  cat >"$work/bin/tailscale" <<'STUB'
#!/usr/bin/env bash
printf '%s|%s\n' "${TS_AUTHKEY:-}" "$*" >"$DEVBOX_TS_CALL"
STUB
  printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/herdr"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/tmux"
  chmod +x "$work/bin/sudo" "$work/bin/tailscale" "$work/bin/herdr" "$work/bin/tmux"
  export DEVBOX_TS_CALL="$work/ts.call" HOME

  ! PATH="$work/bin:$PATH" bash "$ROOT/scripts/devbox-setup" git --name 2>/dev/null
  ! PATH="$work/bin:$PATH" bash "$ROOT/scripts/devbox-setup" ssh --key $'ssh-ed25519 AAAA\nextra' 2>/dev/null
  printf 'tskey-secret\n' | PATH="$work/bin:$PATH" bash "$ROOT/scripts/devbox-setup" tailscale --hostname srv1 --auth-key-stdin >/dev/null
  grep -qx 'tskey-secret|up --ssh --accept-routes --hostname=srv1' "$work/ts.call"

  [[ "$(PATH="$work/bin:$PATH" bash "$ROOT/scripts/devbox-setup" startup status)" == "Startup auto-attach: off" ]]
  PATH="$work/bin:$PATH" bash "$ROOT/scripts/devbox-setup" startup herdr >/dev/null
  test -f "$HOME/.config/devbox/startup.sh"
  [[ $(cat "$HOME/.config/devbox/startup") == "herdr" ]]
  PATH="$work/bin:$PATH" bash "$ROOT/scripts/devbox-setup" startup tmux >/dev/null
  [[ $(cat "$HOME/.config/devbox/startup") == "tmux" ]]
  PATH="$work/bin:$PATH" bash "$ROOT/scripts/devbox-setup" startup off >/dev/null
  [[ ! -e $HOME/.config/devbox/startup ]]
  ! bash "$ROOT/scripts/devbox-setup" startup screen >/dev/null 2>&1
)

# bin/devbox CLI, menu.sh, help, setup forwarding, startup toggles.
! grep -q 'header\.sh' "$ROOT/bin/devbox-sub/menu.sh"
grep -q 'show_header()' "$ROOT/bin/devbox-sub/menu.sh"
grep -q 'exec "\$DEVBOX_PATH/bin/devbox"' "$ROOT/bin/devbox-sub/menu.sh"
grep -q '"Doctor"' "$ROOT/bin/devbox-sub/menu.sh"
grep -q '"Clean"' "$ROOT/bin/devbox-sub/menu.sh"
grep -q 'gum choose "<< Back"' "$ROOT/bin/devbox-sub/menu.sh"
! grep -q 'press Enter to return' "$ROOT/bin/devbox-sub/menu.sh"
"$ROOT/bin/devbox" help | grep -q 'devbox clean'
grep -q '"Startup"' "$ROOT/bin/devbox-sub/menu.sh"
grep -q 'gum choose' "$ROOT/bin/devbox-sub/menu.sh"
grep -q 'bootstrap.sh' "$ROOT/bin/devbox-sub/update.sh"
"$ROOT/bin/devbox" help | grep -q 'devbox doctor'
"$ROOT/bin/devbox" help | grep -q 'devbox startup'
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  HOME="$work/home"
  mkdir -p "$work/bin" "$HOME"
  ln -s "$ROOT/scripts/devbox-setup" "$work/bin/devbox-setup"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/herdr"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/tmux"
  chmod +x "$work/bin/herdr" "$work/bin/tmux"
  export HOME PATH="$work/bin:$PATH"

  "$ROOT/bin/devbox" setup --help | grep -q -- '--auth-key-stdin'
  "$ROOT/bin/devbox" startup --help | grep -q 'devbox startup'
  "$ROOT/bin/devbox" startup on >/dev/null
  [[ $(cat "$HOME/.config/devbox/startup") == "herdr" ]]
  "$ROOT/bin/devbox" startup tmux >/dev/null
  [[ $(cat "$HOME/.config/devbox/startup") == "tmux" ]]
  "$ROOT/bin/devbox" startup off >/dev/null
  "$ROOT/bin/devbox" startup on >/dev/null
  [[ $(cat "$HOME/.config/devbox/startup") == "tmux" ]]
  "$ROOT/bin/devbox" startup disable >/dev/null
  [[ ! -e $HOME/.config/devbox/startup ]]
  "$ROOT/bin/devbox" startup enable >/dev/null
  [[ $(cat "$HOME/.config/devbox/startup") == "tmux" ]]
  printf '# plain\n' >"$HOME/.bashrc"
  "$ROOT/bin/devbox" startup herdr 2>&1 >/dev/null | grep -q 'devbox update'
  ! "$ROOT/bin/devbox" startup screen >/dev/null 2>&1
)

# devbox install & devbox remove subcommands.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  HOME="$work/home"
  devbox_root="$work/devbox"
  mkdir -p "$devbox_root/bin/devbox-sub" "$devbox_root/scripts" "$work/bin" "$HOME"
  cp "$ROOT/bin/devbox" "$devbox_root/bin/devbox"
  cp "$ROOT/bin/devbox-sub/"*.sh "$devbox_root/bin/devbox-sub/"
  cp "$ROOT/scripts/lib.sh" "$devbox_root/scripts/lib.sh"
  cp "$ROOT/scripts/ai-tools.sh" "$devbox_root/scripts/ai-tools.sh"
  cp "$ROOT/scripts/install-terminal.sh" "$devbox_root/scripts/install-terminal.sh"
  printf '\nfind_mise() { command -v mise; }\n' >>"$devbox_root/scripts/lib.sh"
  cat >"$devbox_root/install.sh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$INSTALL_CALLS"
STUB
  cat >"$work/bin/sudo" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$SUDO_CALLS"
STUB
  cat >"$work/bin/mise" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$MISE_CALLS"
(( ${FAKE_MISE_FAIL:-0} == 0 )) || exit 1
STUB
  cat >"$work/bin/dpkg-query" <<'STUB'
#!/usr/bin/env bash
case "${FAKE_TS_STATUS:-installed}" in
  missing) exit 1 ;;
  *) printf '%s' "${FAKE_TS_STATUS:-installed}" ;;
esac
STUB
  cat >"$devbox_root/bootstrap.sh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "${DEVBOX_DIR:-}" >"$BOOTSTRAP_DEVBOX_DIR"
STUB
  printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/gum"
  chmod +x "$devbox_root/install.sh" "$devbox_root/bootstrap.sh" "$work/bin/sudo" "$work/bin/mise" "$work/bin/dpkg-query" "$work/bin/gum"
  export HOME INSTALL_CALLS="$work/install.calls" SUDO_CALLS="$work/sudo.calls" MISE_CALLS="$work/mise.calls" \
    BOOTSTRAP_DEVBOX_DIR="$work/bootstrap.dir"

  # devbox update preserves custom DEVBOX_PATH, honors DEVBOX_DIR, supports --help/--yes/--dry-run.
  (
    unset DEVBOX_DIR
    printf 'y\n' | PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" update >/dev/null
  )
  [[ $(cat "$BOOTSTRAP_DEVBOX_DIR") == "$devbox_root" ]]
  DEVBOX_DIR="$work/explicit-dir" PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" update --yes >/dev/null
  [[ $(cat "$BOOTSTRAP_DEVBOX_DIR") == "$work/explicit-dir" ]]
  "$devbox_root/bin/devbox" update --help | grep -q -- '--dry-run'
  "$devbox_root/bin/devbox" install --help | grep -q 'devbox install'
  "$devbox_root/bin/devbox" remove --help | grep -q 'devbox remove'
  : >"$INSTALL_CALLS"
  rm -f "$BOOTSTRAP_DEVBOX_DIR"
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" update --dry-run >/dev/null
  grep -qx -- '--dry-run' "$INSTALL_CALLS"
  [[ ! -e $BOOTSTRAP_DEVBOX_DIR ]]
  : >"$INSTALL_CALLS"

  # confirm_action works with piped stdin even when gum is on PATH.
  PATH="$work/bin:$PATH" bash -c 'source "$1"; confirm_action "Proceed?"' _ "$devbox_root/bin/devbox-sub/common.sh" <<<'y' >/dev/null
  ! PATH="$work/bin:$PATH" bash -c 'source "$1"; confirm_action "Proceed?"' _ "$devbox_root/bin/devbox-sub/common.sh" </dev/null >/dev/null

  # gum_choose_multi explains empty submit and maps cancel to exit 3 inside DEVBOX_MENU=1 (0 outside).
  empty_gum_err="$(PATH="$work/bin:$PATH" bash -c 'source "$1"; out=""; gum_choose_multi out "Pick" a b' _ "$devbox_root/bin/devbox-sub/common.sh" 2>&1 || true)"
  grep -q 'Nothing selected — press x to select items' <<<"$empty_gum_err"
  printf '#!/usr/bin/env bash\nexit 130\n' >"$work/bin/gum"
  chmod +x "$work/bin/gum"
  set +e
  DEVBOX_MENU=1 PATH="$work/bin:$PATH" bash -c 'source "$1"; out=""; gum_choose_multi out "Pick" a b' _ "$devbox_root/bin/devbox-sub/common.sh" >/dev/null 2>&1
  rc_menu_cancel=$?
  DEVBOX_MENU=0 PATH="$work/bin:$PATH" bash -c 'source "$1"; out=""; gum_choose_multi out "Pick" a b' _ "$devbox_root/bin/devbox-sub/common.sh" >/dev/null 2>&1
  rc_cli_cancel=$?
  set -e
  (( rc_menu_cancel == 3 && rc_cli_cancel == 0 ))
  printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/gum"
  chmod +x "$work/bin/gum"

  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" install tailscale
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" install docker
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" install ai </dev/null
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" install configs
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" install all
  grep -qx -- '--only tailscale' "$INSTALL_CALLS"
  grep -qx -- '--only docker' "$INSTALL_CALLS"
  grep -qx -- '--only ai' "$INSTALL_CALLS"
  grep -qx -- '--only configs' "$INSTALL_CALLS"
  grep -qx -- '--with-docker --with-tailscale --with-ai --ai-tools all --with-fonts --yes' "$INSTALL_CALLS"

  # Granular AI tool installs update mise and persist AI_TOOLS.
  mkdir -p "$HOME/.config/devbox"
  rm -f "$HOME/.config/devbox/config"
  : >"$MISE_CALLS"
  printf 'WITHOUT_AI=1\nWITHOUT_TAILSCALE=0\nWITHOUT_DOCKER=0\nWITHOUT_FONTS=0\nAI_TOOLS=\n' >"$HOME/.config/devbox/config"
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" install opencode >/dev/null
  grep -qx 'use --global --yes node opencode' "$MISE_CALLS"
  grep -qx 'AI_TOOLS=opencode' "$HOME/.config/devbox/config"
  grep -qx 'WITHOUT_AI=0' "$HOME/.config/devbox/config"
  : >"$MISE_CALLS"
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" install claude agy >/dev/null
  grep -qx 'use --global --yes node claude-code antigravity-cli' "$MISE_CALLS"
  grep -qx 'AI_TOOLS=opencode,claude-code,antigravity-cli' "$HOME/.config/devbox/config"

  # devbox install fonts installs Nerd Font (or skips download when already present) and clears WITHOUT_FONTS.
  mkdir -p "$HOME/.local/share/fonts/JetBrainsMonoNerdFont"
  : >"$HOME/.local/share/fonts/JetBrainsMonoNerdFont/JetBrains.ttf"
  printf 'WITHOUT_AI=0\nWITHOUT_TAILSCALE=0\nWITHOUT_DOCKER=0\nWITHOUT_FONTS=1\n' >"$HOME/.config/devbox/config"
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" install fonts >/dev/null
  grep -qx 'WITHOUT_FONTS=0' "$HOME/.config/devbox/config"
  rm -f "$HOME/.config/devbox/config"

  set +e
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" install bogus >/dev/null 2>&1
  rc_inst=$?
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove bogus >/dev/null 2>&1
  rc_rem=$?
  set -e
  (( rc_inst == 2 && rc_rem == 2 ))

  # devbox remove tests run with isolated DEVBOX_SYS_ROOT.
  sysroot="$work/sysroot"
  mkdir -p "$sysroot/etc/apt/sources.list.d" "$sysroot/usr/share/keyrings" "$sysroot/var/lib/tailscale" \
    "$sysroot/etc/apt/keyrings" "$sysroot/etc/docker" "$sysroot/var/lib/docker" "$sysroot/var/lib/containerd"
  export DEVBOX_SYS_ROOT="$sysroot"
  cat >"$work/bin/sudo" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$SUDO_CALLS"
if [[ $1 == "rm" && $2 == "-rf" && $3 == "--" ]]; then
  rm -rf -- "${@:4}"
fi
STUB
  chmod +x "$work/bin/sudo"

  : >"$SUDO_CALLS"
  printf 'y\n' | FAKE_TS_STATUS=installed PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove tailscale >/dev/null
  grep -qx 'apt-get purge -y tailscale' "$SUDO_CALLS"
  grep -qx 'WITHOUT_TAILSCALE=1' "$HOME/.config/devbox/config"

  # tailscale --purge removes repo, keyring, and state under DEVBOX_SYS_ROOT.
  : >"$sysroot/etc/apt/sources.list.d/tailscale.list"
  : >"$sysroot/usr/share/keyrings/tailscale-archive-keyring.gpg"
  mkdir -p "$sysroot/var/lib/tailscale"
  : >"$sysroot/var/lib/tailscale/tailscaled.state"
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove tailscale --purge --yes >/dev/null
  [[ ! -e $sysroot/etc/apt/sources.list.d/tailscale.list ]]
  [[ ! -e $sysroot/usr/share/keyrings/tailscale-archive-keyring.gpg ]]
  [[ ! -e $sysroot/var/lib/tailscale ]]

  rm -f "$HOME/.config/devbox/config"
  : >"$SUDO_CALLS"
  printf 'y\n' | FAKE_TS_STATUS=missing PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove tailscale >/dev/null
  ! grep -qx 'apt-get purge -y tailscale' "$SUDO_CALLS"
  grep -qx 'WITHOUT_TAILSCALE=1' "$HOME/.config/devbox/config"

  rm -f "$HOME/.config/devbox/config"
  : >"$SUDO_CALLS"
  printf 'y\n' | FAKE_TS_STATUS=not-installed PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove tailscale >/dev/null
  ! grep -qx 'apt-get purge -y tailscale' "$SUDO_CALLS"
  grep -qx 'WITHOUT_TAILSCALE=1' "$HOME/.config/devbox/config"

  rm -f "$HOME/.config/devbox/config"
  ! (printf 'y\n' | FAKE_MISE_FAIL=1 PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove ai >/dev/null 2>&1)
  [[ ! -e $HOME/.config/devbox/config ]]

  : >"$MISE_CALLS"
  printf 'y\n' | PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove ai >/dev/null
  grep -qx 'unuse --global --yes opencode claude-code codex antigravity-cli pi aqua:modem-dev/hunk' "$MISE_CALLS"
  grep -qx 'WITHOUT_AI=1' "$HOME/.config/devbox/config"

  # Granular AI removal: non-purge leaves folders, --purge deletes them, last tool flips WITHOUT_AI=1.
  mkdir -p "$HOME/.config/devbox" "$HOME/.codex" "$HOME/.config/codex" "$HOME/.cache/codex" "$HOME/.config/opencode" "$HOME/.agents"
  printf 'WITHOUT_AI=0\nWITHOUT_TAILSCALE=0\nWITHOUT_DOCKER=0\nWITHOUT_FONTS=0\nAI_TOOLS=opencode,codex\n' >"$HOME/.config/devbox/config"
  : >"$MISE_CALLS"
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove codex --yes >/dev/null
  grep -qx 'unuse --global --yes codex' "$MISE_CALLS"
  grep -qx 'AI_TOOLS=opencode' "$HOME/.config/devbox/config"
  grep -qx 'WITHOUT_AI=0' "$HOME/.config/devbox/config"
  [[ -d $HOME/.codex && -d $HOME/.config/opencode && -d $HOME/.agents ]]

  # --dry-run touches nothing.
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove codex --purge --dry-run >/dev/null
  [[ -d $HOME/.codex && -d $HOME/.config/codex && -d $HOME/.cache/codex ]]

  # --purge deletes codex folders and leaves opencode + ~/.agents intact.
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove codex --purge --yes >/dev/null
  [[ ! -e $HOME/.codex && ! -e $HOME/.config/codex && ! -e $HOME/.cache/codex ]]
  [[ -d $HOME/.config/opencode && -d $HOME/.agents ]]

  # Removing the last AI tool flips WITHOUT_AI=1 and removes ~/.agents on --purge.
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove opencode --purge --yes >/dev/null
  grep -qx 'WITHOUT_AI=1' "$HOME/.config/devbox/config"
  grep -qx 'AI_TOOLS=' "$HOME/.config/devbox/config"
  [[ ! -e $HOME/.config/opencode && ! -e $HOME/.agents ]]

  # antigravity-cli --purge removes empty ~/.gemini, preserves non-empty ~/.gemini.
  mkdir -p "$HOME/.gemini/antigravity-cli"
  printf 'WITHOUT_AI=0\nAI_TOOLS=antigravity-cli\n' >"$HOME/.config/devbox/config"
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove agy --purge --yes >/dev/null
  [[ ! -e $HOME/.gemini ]]

  mkdir -p "$HOME/.gemini/antigravity-cli"
  : >"$HOME/.gemini/other.json"
  printf 'WITHOUT_AI=0\nAI_TOOLS=antigravity-cli\n' >"$HOME/.config/devbox/config"
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove antigravity-cli --purge --yes >/dev/null
  [[ ! -e $HOME/.gemini/antigravity-cli && -f $HOME/.gemini/other.json ]]

  # devbox remove agy resolves mise alias 'agy', unuses it, and runs reshim.
  mkdir -p "$HOME/.config/mise"
  printf '[tools]\nagy = "latest"\n' >"$HOME/.config/mise/config.toml"
  printf 'WITHOUT_AI=0\nAI_TOOLS=antigravity-cli\n' >"$HOME/.config/devbox/config"
  : >"$MISE_CALLS"
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove agy --yes >/dev/null
  grep -qx 'unuse --global --yes agy' "$MISE_CALLS"
  grep -qx 'reshim' "$MISE_CALLS"
  rm -f "$HOME/.config/mise/config.toml"

  # docker --purge removes docker packages, repo, keyring, daemon.json, and /var/lib/docker under DEVBOX_SYS_ROOT.
  : >"$sysroot/etc/apt/sources.list.d/docker.list"
  : >"$sysroot/etc/apt/keyrings/docker.asc"
  : >"$sysroot/etc/docker/daemon.json"
  mkdir -p "$sysroot/var/lib/docker/volumes" "$sysroot/var/lib/containerd"
  : >"$SUDO_CALLS"
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove docker --purge --yes >/dev/null
  grep -q '^apt-get purge -y docker-ce' "$SUDO_CALLS"
  grep -qx 'WITHOUT_DOCKER=1' "$HOME/.config/devbox/config"
  [[ ! -e $sysroot/etc/apt/sources.list.d/docker.list && ! -e $sysroot/etc/apt/keyrings/docker.asc ]]
  [[ ! -e $sysroot/etc/docker/daemon.json && ! -e $sysroot/var/lib/docker && ! -e $sysroot/var/lib/containerd ]]

  # fonts and node removal.
  mkdir -p "$HOME/.local/share/fonts/JetBrainsMonoNerdFont"
  : >"$HOME/.local/share/fonts/JetBrainsMonoNerdFont/JetBrains.ttf"
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove fonts --yes >/dev/null
  [[ ! -e $HOME/.local/share/fonts/JetBrainsMonoNerdFont ]]
  grep -qx 'WITHOUT_FONTS=1' "$HOME/.config/devbox/config"

  : >"$MISE_CALLS"
  PATH="$work/bin:$PATH" "$devbox_root/bin/devbox" remove node --yes >/dev/null
  grep -qx 'unuse --global --yes node' "$MISE_CALLS"

  # devbox clean --dry-run preserves everything; --all --yes cleans orphans (not enabled), backups, logs, mise, apt.
  mkdir -p "$HOME/.codex" "$HOME/.config/opencode" "$HOME/.config/tmux" "$HOME/.local/state/devbox"
  : >"$HOME/.bashrc.backup.20261230120000"
  : >"$HOME/.config/tmux/tmux.conf.backup.20261230120000"
  : >"$HOME/.local/state/devbox/install.log"
  printf 'WITHOUT_AI=0\nWITHOUT_TAILSCALE=0\nWITHOUT_DOCKER=0\nWITHOUT_FONTS=0\nAI_TOOLS=opencode\n' >"$HOME/.config/devbox/config"
  cat >"$work/bin/apt-get" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
  chmod +x "$work/bin/apt-get"
  mkdir -p "$work/clean-sysbin"
  for util in bash dirname cat grep head uname awk sed env find sort du rm mkdir mktemp mv stat chmod cp; do
    ln -snf "$(command -v "$util")" "$work/clean-sysbin/$util"
  done
  cat >"$work/bin/mise" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$MISE_CALLS"
case "$*" in
  *" ls --prunable --no-header")
    printf 'agy    1.1.27\ncodex  0.153.4\n'
    ;;
esac
(( ${FAKE_MISE_FAIL:-0} == 0 )) || exit 1
STUB
  chmod +x "$work/bin/mise"
  dry_clean="$(PATH="$work/bin:$work/clean-sysbin" "$devbox_root/bin/devbox" clean --dry-run)"
  grep -q 'mise:     2 prunable version(s) + cache' <<<"$dry_clean"
  grep -q 'orphans:  2 leftover AI CLI path' <<<"$dry_clean"
  grep -q 'backups:  2 DevBox config backup file' <<<"$dry_clean"
  grep -q 'logs:     1 install log file' <<<"$dry_clean"
  [[ -d $HOME/.claude && -d $HOME/.codex && -d $HOME/.config/opencode && -f $HOME/.bashrc.backup.20261230120000 && -f $HOME/.local/state/devbox/install.log ]]

  : >"$MISE_CALLS"
  : >"$SUDO_CALLS"
  PATH="$work/bin:$work/clean-sysbin" "$devbox_root/bin/devbox" clean --all --yes >/dev/null
  grep -qx 'prune --yes' "$MISE_CALLS"
  grep -qx 'cache clear' "$MISE_CALLS"
  grep -qx 'apt-get autoremove -y' "$SUDO_CALLS"
  grep -qx 'apt-get clean' "$SUDO_CALLS"
  [[ ! -e $HOME/.claude && ! -e $HOME/.codex && -d $HOME/.config/opencode ]]
  [[ ! -e $HOME/.bashrc.backup.20261230120000 && ! -e $HOME/.config/tmux/tmux.conf.backup.20261230120000 ]]
  [[ ! -e $HOME/.local/state/devbox/install.log ]]

  # Interactive install/remove pickers filter items by mise state and leftover folders.
  (
    pwork="$(mktemp -d)"
    trap 'rm -rf "$pwork"' EXIT
    HOME="$pwork/home"
    mkdir -p "$HOME/.claude" "$pwork/bin"
    export HOME GUM_CALL_LOG="$pwork/gum.log" GUM_STEP_FILE="$pwork/gum.step"
    printf '0\n' >"$GUM_STEP_FILE"
    cat >"$pwork/bin/gum" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$GUM_CALL_LOG"
step="$(cat "$GUM_STEP_FILE")"
if [[ $step == "0" ]]; then
  printf '1\n' >"$GUM_STEP_FILE"
  printf 'AI CLIs\n'
  exit 0
fi
exit 130
STUB
    cat >"$pwork/bin/mise" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *" ls --global --installed --no-header"|*" ls --installed --no-header")
    printf 'opencode  2.7.0    ~/.config/mise/config.toml  latest\n'
    printf 'codex     0.180.0  ~/.config/mise/config.toml  latest\n'
    if [[ ${FAKE_ALL_AI:-0} == "1" ]]; then
      printf 'claude-code  2.0.0  ~/.config/mise/config.toml  latest\n'
      printf 'agy          1.6.6  ~/.config/mise/config.toml  latest\n'
      printf 'pi           1.0.0  ~/.config/mise/config.toml  latest\n'
      printf 'aqua:modem-dev/hunk  0.27.0  ~/.config/mise/config.toml  latest\n'
    fi
    ;;
esac
STUB
    cat >"$pwork/bin/dpkg-query" <<'STUB'
#!/usr/bin/env bash
case "${FAKE_PKGS:-}" in
  *"${*: -1}"*) printf 'installed' ;;
  *) printf 'not-installed' ;;
esac
STUB
    chmod +x "$pwork/bin/gum" "$pwork/bin/mise" "$pwork/bin/dpkg-query"

    # Install picker hides OpenCode/Codex/Docker and shows single-column labels without raw package slugs.
    : >"$GUM_CALL_LOG"; printf '0\n' >"$GUM_STEP_FILE"
    FAKE_PKGS="docker-ce" PATH="$pwork/bin:$PATH" "$devbox_root/bin/devbox" install >/dev/null || true
    ! grep -q 'Docker ' "$GUM_CALL_LOG"
    grep -q 'Tailscale ' "$GUM_CALL_LOG"
    install_ai_args="$(tail -n 1 "$GUM_CALL_LOG")"
    grep -q 'Claude Code' <<<"$install_ai_args"
    grep -q 'Antigravity CLI' <<<"$install_ai_args"
    grep -q ' Pi' <<<"$install_ai_args"
    grep -q 'Hunk (git diff TUI)' <<<"$install_ai_args"
    ! grep -q 'claude-code' <<<"$install_ai_args"
    ! grep -q 'antigravity-cli' <<<"$install_ai_args"
    ! grep -q 'OpenCode' <<<"$install_ai_args"
    ! grep -q 'Codex' <<<"$install_ai_args"

    # Selecting display label "Claude Code" resolves back to canonical tool ID "claude-code".
    cat >"$pwork/bin/gum" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$GUM_CALL_LOG"
step="$(cat "$GUM_STEP_FILE")"
if [[ $step == "0" ]]; then
  printf '1\n' >"$GUM_STEP_FILE"
  printf 'AI CLIs\n'
else
  printf 'Claude Code\n'
fi
exit 0
STUB
    cat >"$pwork/bin/mise" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$MISE_CALLS"
case "$*" in
  *" ls --global --installed --no-header"|*" ls --installed --no-header")
    printf 'opencode  2.7.0    ~/.config/mise/config.toml  latest\n'
    printf 'codex     0.180.0  ~/.config/mise/config.toml  latest\n'
    if [[ ${FAKE_ALL_AI:-0} == "1" ]]; then
      printf 'claude-code  2.0.0  ~/.config/mise/config.toml  latest\n'
      printf 'agy          1.6.6  ~/.config/mise/config.toml  latest\n'
      printf 'pi           1.0.0  ~/.config/mise/config.toml  latest\n'
      printf 'aqua:modem-dev/hunk  0.27.0  ~/.config/mise/config.toml  latest\n'
    fi
    ;;
esac
STUB
    chmod +x "$pwork/bin/gum" "$pwork/bin/mise"
    : >"$GUM_CALL_LOG"; : >"$MISE_CALLS"; printf '0\n' >"$GUM_STEP_FILE"
    FAKE_PKGS="docker-ce" PATH="$pwork/bin:$PATH" "$devbox_root/bin/devbox" install >/dev/null
    grep -qx 'use --global --yes node claude-code' "$MISE_CALLS"

    # Restore cancelling gum stub for remaining picker checks.
    cat >"$pwork/bin/gum" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$GUM_CALL_LOG"
step="$(cat "$GUM_STEP_FILE")"
if [[ $step == "0" ]]; then
  printf '1\n' >"$GUM_STEP_FILE"
  printf 'AI CLIs\n'
  exit 0
fi
exit 130
STUB
    chmod +x "$pwork/bin/gum"

    # Remove picker shows OpenCode, Codex, Claude Code [folders only], Docker; hides others and raw slugs.
    : >"$GUM_CALL_LOG"; printf '0\n' >"$GUM_STEP_FILE"
    FAKE_PKGS="docker-ce" PATH="$pwork/bin:$PATH" "$devbox_root/bin/devbox" remove >/dev/null || true
    grep -q 'Docker ' "$GUM_CALL_LOG"
    ! grep -q 'Tailscale ' "$GUM_CALL_LOG"
    remove_ai_args="$(tail -n 1 "$GUM_CALL_LOG")"
    grep -q 'OpenCode' <<<"$remove_ai_args"
    grep -q 'Codex' <<<"$remove_ai_args"
    grep -q 'Claude Code \[folders only\]' <<<"$remove_ai_args"
    ! grep -q 'claude-code' <<<"$remove_ai_args"
    ! grep -q 'Antigravity CLI' <<<"$remove_ai_args"
    ! grep -q ' Pi' <<<"$remove_ai_args"
    ! grep -q 'Hunk (git diff TUI)' <<<"$remove_ai_args"

    # When all AI CLIs are installed, install picker hides AI CLIs and pick_ai_tools_interactive prints clear message.
    : >"$GUM_CALL_LOG"; printf '0\n' >"$GUM_STEP_FILE"
    all_ai_out="$(FAKE_ALL_AI=1 PATH="$pwork/bin:$PATH" "$devbox_root/bin/devbox" install)"
    ! grep -q 'AI CLIs' "$GUM_CALL_LOG"
    grep -q 'All AI CLIs are already installed.' <<<"$all_ai_out"

    # When nothing is installed and no leftover folders exist, remove picker prints clear message.
    rm -rf "$HOME/.claude"
    cat >"$pwork/bin/mise" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
    chmod +x "$pwork/bin/mise"
    rem_empty="$(FAKE_PKGS="" PATH="$pwork/bin:$PATH" "$devbox_root/bin/devbox" remove)"
    grep -q 'No optional components are currently installed.' <<<"$rem_empty"
  )
)

# devbox doctor & devbox status: healthy sandboxed run exits 0; missing referenced startup.sh exits 1.
(
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  HOME="$work/home"
  mkdir -p "$work/bin" "$HOME/.config/devbox" "$HOME/.ssh" "$HOME/.local/state/devbox/migrations"
  for cmd in systemctl id git gh tailscale mise herdr tmux nvim starship gum; do
    cat >"$work/bin/$cmd" <<STUB
#!/usr/bin/env bash
case "$cmd:\${1:-}" in
  id:*) echo "docker" ;;
  tailscale:ip) echo "100.64.0.1" ;;
  git:config) echo "dev@example.test" ;;
esac
exit 0
STUB
    chmod +x "$work/bin/$cmd"
  done
  printf 'ID=ubuntu\nPRETTY_NAME="Ubuntu 24.04"\n' >"$work/os-release"
  printf 'PATH DEFAULT=/usr/bin:@{HOME}/.local/share/mise/shims\n' >"$work/pam_env.conf"
  printf 'PasswordAuthentication no\n' >"$work/00-devbox-key-only.conf"
  printf 'ssh-ed25519 AAAA user@test\n' >"$HOME/.ssh/authorized_keys"
  printf 'source "$HOME/.config/devbox/startup.sh"\n' >"$HOME/.bashrc"
  printf '# startup.sh\n' >"$HOME/.config/devbox/startup.sh"
  : >"$HOME/.local/state/devbox/installed"
  for m in "$ROOT/migrations"/*.sh; do
    : >"$HOME/.local/state/devbox/migrations/${m##*/}"
  done

  export HOME PATH="$work/bin:$PATH" OS_RELEASE_FILE="$work/os-release" OS_ARCHITECTURE="amd64" \
    PAM_ENV_FILE="$work/pam_env.conf" SSHD_KEY_ONLY_CONF="$work/00-devbox-key-only.conf"

  "$ROOT/bin/devbox" status --help | grep -q 'devbox doctor'
  healthy_out="$("$ROOT/bin/devbox" doctor)"
  for sec in "System & Services" "Shell & Multiplexer" "Onboarding" "DevBox State" "Summary: 0 errors, 0 warnings"; do
    grep -q "$sec" <<<"$healthy_out"
  done

  printf 'PATH DEFAULT=/usr/bin:/bin\n' >"$work/pam_env.conf"
  pam_out="$("$ROOT/bin/devbox" doctor)"
  grep -q 'Summary: 0 errors, 1 warnings' <<<"$pam_out"
  grep -q './install.sh --only base' <<<"$pam_out"
  ! grep -q 'devbox install configs' <<<"$pam_out"
  printf 'PATH DEFAULT=/usr/bin:@{HOME}/.local/share/mise/shims\n' >"$work/pam_env.conf"

  # devbox doctor treats socket-activated ssh.socket as healthy.
  cat >"$work/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  "is-active --quiet ssh.socket"|"is-active --quiet docker") exit 0 ;;
  *) exit 1 ;;
esac
STUB
  chmod +x "$work/bin/systemctl"
  sock_out="$("$ROOT/bin/devbox" doctor)"
  grep -q 'SSH service: active' <<<"$sock_out"
  grep -q 'Summary: 0 errors, 0 warnings' <<<"$sock_out"

  # devbox doctor honors WITHOUT_DOCKER=1 even when docker service is inactive, and checks explicit AI_TOOLS.
  mkdir -p "$HOME/.config/devbox"
  cat >"$work/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
[[ "$*" == "is-active --quiet ssh.socket" ]]
STUB
  chmod +x "$work/bin/systemctl"
  mkdir -p "$work/sysbin"
  for util in bash dirname cat grep head uname awk sed env; do
    ln -snf "$(command -v "$util")" "$work/sysbin/$util"
  done
  mkdir -p "$work/devbox-doc/bin/devbox-sub" "$work/devbox-doc/scripts"
  cp "$ROOT/bin/devbox" "$work/devbox-doc/bin/devbox"
  cp "$ROOT/bin/devbox-sub/"*.sh "$work/devbox-doc/bin/devbox-sub/"
  cp "$ROOT/scripts/lib.sh" "$work/devbox-doc/scripts/lib.sh"
  cp "$ROOT/scripts/ai-tools.sh" "$work/devbox-doc/scripts/ai-tools.sh"
  printf '\nfind_mise() { command -v mise; }\n' >>"$work/devbox-doc/scripts/lib.sh"
  printf 'WITHOUT_DOCKER=1\nWITHOUT_AI=0\nAI_TOOLS=opencode\n' >"$HOME/.config/devbox/config"
  # External opencode binary outside mise is ignored by AI CLI detection.
  printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/opencode"
  chmod +x "$work/bin/opencode"
  set +e
  ai_miss_out="$(PATH="$work/bin:$work/sysbin" "$work/devbox-doc/bin/devbox" doctor)"
  rc_ai_miss=$?
  set -e
  (( rc_ai_miss == 0 ))
  grep -q 'Docker: skipped (WITHOUT_DOCKER=1)' <<<"$ai_miss_out"
  grep -q 'AI CLIs not installed: opencode' <<<"$ai_miss_out"
  cat >"$work/bin/mise" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *" ls --global --installed --no-header"|*" ls --installed --no-header")
    printf 'opencode  1.0.0    ~/.config/mise/config.toml  latest\n'
    ;;
esac
STUB
  chmod +x "$work/bin/mise"
  ai_ok_out="$(PATH="$work/bin:$work/sysbin" "$work/devbox-doc/bin/devbox" doctor)"
  grep -q 'AI CLIs installed: opencode' <<<"$ai_ok_out"
  grep -q 'Summary: 0 errors, 0 warnings' <<<"$ai_ok_out"

  # devbox doctor rejects stale shims and recognizes mise-installed aliases even off PATH.
  mkdir -p "$HOME/.local/share/mise/shims" "$HOME/.config/mise"
  printf '#!/usr/bin/env bash\nexit 1\n' >"$HOME/.local/share/mise/shims/claude"
  chmod +x "$HOME/.local/share/mise/shims/claude"
  printf '[tools]\nclaude-code = "latest"\nagy = "latest"\n' >"$HOME/.config/mise/config.toml"
  printf 'WITHOUT_DOCKER=1\nWITHOUT_AI=0\nAI_TOOLS=claude-code,antigravity-cli\n' >"$HOME/.config/devbox/config"
  cat >"$work/bin/mise" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *" ls --global --installed --no-header"|*" ls --installed --no-header")
    printf 'agy    1.6.6    ~/.config/mise/config.toml  latest\n'
    ;;
esac
STUB
  chmod +x "$work/bin/mise"
  stale_doc_out="$(PATH="$HOME/.local/share/mise/shims:$work/bin:$work/sysbin" "$work/devbox-doc/bin/devbox" doctor)"
  grep -q 'AI CLIs installed: antigravity-cli' <<<"$stale_doc_out"
  grep -q 'AI CLIs not installed: claude-code' <<<"$stale_doc_out"
  rm -rf "$HOME/.local/share/mise" "$HOME/.config/mise"
  cat >"$work/bin/mise" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *" ls --global --installed --no-header"|*" ls --installed --no-header")
    printf 'opencode  1.0.0    ~/.config/mise/config.toml  latest\n'
    ;;
esac
STUB
  chmod +x "$work/bin/mise"
  printf 'WITHOUT_DOCKER=1\nWITHOUT_AI=0\nAI_TOOLS=opencode\n' >"$HOME/.config/devbox/config"

  # devbox doctor warns on orphan AI CLI folders and suggests devbox clean --orphans.
  mkdir -p "$HOME/.codex"
  orphan_out="$(PATH="$work/bin:$work/sysbin" "$work/devbox-doc/bin/devbox" doctor)"
  grep -q 'Leftover AI CLI folders found (1 paths)' <<<"$orphan_out"
  grep -q 'devbox clean --orphans' <<<"$orphan_out"
  rm -rf "$HOME/.codex"
  clean_doc_out="$(PATH="$work/bin:$work/sysbin" "$work/devbox-doc/bin/devbox" doctor)"
  grep -q 'Summary: 0 errors, 0 warnings' <<<"$clean_doc_out"
  rm -rf "$work/devbox-doc"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$work/bin/mise"
  chmod +x "$work/bin/mise"
  rm -f "$HOME/.config/devbox/config" "$work/bin/opencode"
  cat >"$work/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  "is-active --quiet ssh.socket"|"is-active --quiet docker") exit 0 ;;
  *) exit 1 ;;
esac
STUB
  chmod +x "$work/bin/systemctl"

  rm -f "$HOME/.config/devbox/startup.sh"
  set +e
  broken_out="$("$ROOT/bin/devbox" status 2>&1)"
  rc_doc=$?
  set -e
  (( rc_doc == 1 ))
  grep -q 'Suggested actions:' <<<"$broken_out"
  grep -q 'devbox install configs' <<<"$broken_out"
)
