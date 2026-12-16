#!/usr/bin/env bash
tailscale_apt_repo_specs() {
  local base_url="https://pkgs.tailscale.com/stable/${OS_ID}"
  printf '%s\n' \
    "Adding Tailscale APT repository|${base_url}/${OS_CODENAME}.noarmor.gpg|/usr/share/keyrings/tailscale-archive-keyring.gpg|/etc/apt/sources.list.d/tailscale.list|deb [signed-by=/usr/share/keyrings/tailscale-archive-keyring.gpg] ${base_url} ${OS_CODENAME} main"
}

setup_tailscale_apt_repo() {
  local -a specs=()
  mapfile -t specs < <(tailscale_apt_repo_specs)
  setup_apt_repos "${specs[@]}"
}

install_tailscale() {
  log "Installing Tailscale"
  if (( ${APT_REPOS_PREPARED:-0} == 0 )); then
    setup_tailscale_apt_repo
  fi
  install_apt_packages tailscale
  if (( ${DRY_RUN:-0} == 0 )) && ! tailscale ip -4 >/dev/null 2>&1; then
    warn "Run 'sudo tailscale up' after installation to authenticate this server."
  fi
}
