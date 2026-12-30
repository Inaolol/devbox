#!/usr/bin/env bash
docker_apt_repo_specs() {
  local docker_base_url="https://download.docker.com/linux/${OS_ID}"
  printf '%s\n' \
    "Adding Docker APT repository|${docker_base_url}/gpg|/etc/apt/keyrings/docker.asc|/etc/apt/sources.list.d/docker.list|deb [arch=${OS_ARCHITECTURE} signed-by=/etc/apt/keyrings/docker.asc] ${docker_base_url} ${OS_CODENAME} stable"
}

setup_docker_apt_repo() {
  local -a specs=()
  mapfile -t specs < <(docker_apt_repo_specs)
  setup_apt_repos "${specs[@]}"
}

DOCKER_DAEMON_CONFIG_CHANGED=0

configure_docker_daemon() {
  DOCKER_DAEMON_CONFIG_CHANGED=0
  local daemon_json="/etc/docker/daemon.json"
  [[ -e $daemon_json ]] && return 0

  if (( ${DRY_RUN:-0} == 1 )); then
    echo "+ write $daemon_json (log rotation: 10m x 5)"
    DOCKER_DAEMON_CONFIG_CHANGED=1
    return 0
  fi

  local tmp
  tmp="$(mktemp)"
  register_temp_dir "$tmp"
  cat >"$tmp" <<'EOF'
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "5"
  }
}
EOF
  [[ -d /etc/docker ]] || run_step "Creating Docker config directory" sudo install -d -m 0755 /etc/docker
  run_step "Configuring Docker log rotation" sudo install -o root -g root -m 0644 "$tmp" "$daemon_json"
  DOCKER_DAEMON_CONFIG_CHANGED=1
  rm -f "$tmp"
}

install_docker() {
  log "Installing Docker Engine from Docker's official ${OS_ID} repository"
  remove_conflicting_docker_packages
  if (( ${APT_REPOS_PREPARED:-0} == 0 )); then
    setup_docker_apt_repo
  fi

  # Write daemon.json before apt installs docker-ce so dockerd starts with log rotation active.
  configure_docker_daemon
  install_apt_packages docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  if (( ${DRY_RUN:-0} == 0 )) && systemctl is-enabled --quiet docker 2>/dev/null && systemctl is-active --quiet docker 2>/dev/null; then
    if (( DOCKER_DAEMON_CONFIG_CHANGED == 1 )); then
      run_step "Reloading Docker daemon configuration" sudo systemctl restart docker
    fi
  else
    run_step "Enabling Docker service" sudo systemctl enable --now docker
  fi
  local current_user="${USER:-$(id -un)}"
  if ! id -nG "$current_user" | grep -qw docker; then
    run_step "Adding $current_user to docker group" sudo usermod -aG docker "$current_user"
  fi
  warn "Docker-published ports bypass UFW rules. Restrict them with firewall rules in the DOCKER-USER chain."
}

remove_conflicting_docker_packages() {
  local status pkg
  status="$(dpkg-query -W -f='${db:Status-Abbrev}' docker-ce 2>/dev/null || true)"
  if [[ $status == "ii "* ]]; then
    return 0
  fi

  local -a installed_conflicts=()
  local -a conflicts=(docker.io docker-compose docker-doc podman-docker containerd runc)

  while IFS=$'\t' read -r pkg status; do
    if [[ $status == "ii "* ]]; then
      installed_conflicts+=("$pkg")
    fi
  done < <(dpkg-query -W -f='${Package}\t${db:Status-Abbrev}\n' "${conflicts[@]}" 2>/dev/null || true)

  if (( ${#installed_conflicts[@]} > 0 )); then
    log "Removing packages that conflict with Docker CE: ${installed_conflicts[*]}"
    run_step "Removing conflicting Docker packages" sudo apt-get remove -y "${installed_conflicts[@]}"
  fi
}
