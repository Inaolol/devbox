#!/usr/bin/env bash
# Pinned upstream revisions. Omadots shell files are sourced by every login
# shell, so upstream changes must land deliberately: bump the SHA, review the
# diff, commit. Get the current HEAD with:
#   git ls-remote https://github.com/omacom-io/omadots.git HEAD
OMADOTS_REF="556354683664f4143776296d76df75c0fa29059a"
LAZYVIM_STARTER_REF="803bc181d7c0d6d5eeba9274d9be49b287294d99"

clone_pinned() {
  local repo="$1" ref="$2" target="$3"
  mkdir -p "$target"
  git -C "$target" init -q
  git -C "$target" remote add origin "$repo"
  git -C "$target" fetch --depth 1 --quiet origin "$ref"
  git -C "$target" checkout --quiet --force FETCH_HEAD
  if [[ $(git -C "$target" rev-parse HEAD) != "$ref" ]]; then
    echo "Pinned checkout mismatch for $repo: expected $ref, got $(git -C "$target" rev-parse HEAD)" >&2
    return 1
  fi
}

# Updates refresh only the config files that are safe to replace wholesale:
# tmux from pinned upstream Omadots, plus DevBox's Omarchy-style starship,
# herdr, and managed startup hook configs. Everything else stays user-owned.
# Auth state lives outside these files (GitHub in ~/.config/gh, Tailscale in
# /var/lib/tailscale, SSH keys in ~/.ssh), and onboarding is never replayed, so
# auth is never lost.
refresh_configs() {
  log "Refreshing managed herdr, tmux, starship, and startup configuration"
  local temp_dir base_url

  if (( ${DRY_RUN:-0} == 1 )); then
    echo "+ refresh tmux.conf, starship.toml, herdr/config.toml, and devbox/startup.sh with timestamped backups"
    return
  fi

  temp_dir="$(mktemp -d)"
  register_temp_dir "$temp_dir"
  base_url="https://raw.githubusercontent.com/omacom-io/omadots/${OMADOTS_REF}/config"

  run_step "Downloading pinned tmux.conf" \
    curl -fsSL --proto '=https' --tlsv1.2 --retry 3 --max-time 30 \
    "${base_url}/tmux/tmux.conf" -o "$temp_dir/tmux.conf"

  install_managed_file --diff "$temp_dir/tmux.conf" "$HOME/.config/tmux/tmux.conf"
  install_managed_file --diff "$REPO_ROOT/configs/starship.toml" "$HOME/.config/starship.toml"
  install_managed_file --diff "$REPO_ROOT/configs/herdr/config.toml" "$HOME/.config/herdr/config.toml"
  install_managed_file --diff "$REPO_ROOT/configs/shell/devbox-startup" "$HOME/.config/devbox/startup.sh"

  ln -snf "$HOME/.config/tmux/tmux.conf" "$HOME/.tmux.conf"
  rm -rf "$temp_dir"
}

install_managed_file() {
  local show_diff=0
  if [[ ${1:-} == "--diff" ]]; then
    show_diff=1
    shift
  fi
  local src="$1" dst="$2" backup="" ts=""
  [[ -f $src ]] || return 0
  if [[ -f $dst && ! -L $dst ]] && cmp -s "$src" "$dst"; then
    return 0
  fi
  if [[ -e $dst || -L $dst ]]; then
    printf -v ts '%(%Y%m%d%H%M%S)T' -1
    backup="${dst}.backup.${ts}"
    run mv "$dst" "$backup"
    log "Backed up $dst to $backup"
  fi
  [[ $dst == */* ]] && mkdir -p "${dst%/*}"
  run install -m 0644 "$src" "$dst"
  if (( show_diff == 1 )) && [[ -n $backup && -f $backup ]] && ! cmp -s "$dst" "$backup"; then
    log "Changes to $dst:"
    diff -u "$backup" "$dst" | sed 's/^/  /' || true
  fi
}

fetch_pinned_repos() {
  local temp_dir="$1"
  local omadots_pid lazyvim_pid status=0

  clone_pinned https://github.com/omacom-io/omadots.git "$OMADOTS_REF" "$temp_dir/omadots" &
  omadots_pid=$!
  clone_pinned https://github.com/LazyVim/starter.git "$LAZYVIM_STARTER_REF" "$temp_dir/lazyvim" &
  lazyvim_pid=$!

  wait "$omadots_pid" || status=1
  wait "$lazyvim_pid" || status=1
  return "$status"
}

install_configs() {
  log "Installing Omarchy-style shell, herdr, tmux, and LazyVim configuration"
  local temp_dir git_name git_email

  if (( ${DRY_RUN:-0} == 1 )); then
    echo "+ clone https://github.com/omacom-io/omadots.git and install its authoritative shell, tmux, and LazyVim configs"
    echo "+ install Omarchy-matched herdr/config.toml, starship.toml, and delta git pager"
    echo "+ preserve existing configuration with timestamped backups"
    echo "+ install Debian/Ubuntu Omaterm aliases and safe interactive herdr/tmux startup"
    echo "+ install DevBox Neovim and lazygit tweaks"
    return
  fi

  temp_dir="$(mktemp -d)"
  register_temp_dir "$temp_dir"
  run_step "Fetching pinned Omadots and LazyVim configs" fetch_pinned_repos "$temp_dir"

  # Git may store global identity in ~/.config/git/config, which Omadots
  # replaces below. Keep the machine-specific identity across updates.
  git_name="$(git config --global --get user.name 2>/dev/null || true)"
  git_email="$(git config --global --get user.email 2>/dev/null || true)"

  mkdir -p "$HOME/.config"
  backup_path "$HOME/.config/nvim"
  mv "$temp_dir/lazyvim" "$HOME/.config/nvim"
  rm -rf "$HOME/.config/nvim/.git"

  local upstream_path name target
  # install-terminal and install-ai write [tools] into ~/.config/mise/config.toml.
  # Omadots' copy would drop that section, so carry [tools] and [tools.*] over.
  local mise_tools=""
  if [[ -f $HOME/.config/mise/config.toml ]]; then
    mise_tools="$(awk '
      /^\[tools\]/ || /^\[tools\./ { p=1; print; next }
      /^\[/ && p { p=0 }
      p { print }
    ' "$HOME/.config/mise/config.toml")"
  fi

  for upstream_path in "$temp_dir"/omadots/config/*; do
    name="${upstream_path##*/}"
    target="$HOME/.config/$name"
    # nvim was deliberately created from LazyVim/starter immediately above.
    if [[ $name != "nvim" ]]; then
      backup_path "$target"
    fi
    cp -rf "$upstream_path" "$HOME/.config/"
  done

  # Omadots stays authoritative for shell init; DevBox overrides Starship and
  # Herdr to match Omarchy's prompt and tmux-keybound workspace defaults.
  install -m 0644 "$REPO_ROOT/configs/starship.toml" "$HOME/.config/starship.toml"
  install_managed_file "$REPO_ROOT/configs/herdr/config.toml" "$HOME/.config/herdr/config.toml"
  install_managed_file "$REPO_ROOT/configs/shell/devbox-startup" "$HOME/.config/devbox/startup.sh"

  install -m 0644 "$REPO_ROOT/configs/shell/devbox-server" \
    "$HOME/.config/shell/devbox-server"

  install_devbox_editor_configs

  if [[ -n $mise_tools ]]; then
    mkdir -p "$HOME/.config/mise"
    local has_mise_tool_entries=0
    if [[ -f $HOME/.config/mise/config.toml ]] && awk '
      /^\[tools\]/ || /^\[tools\./ { p=1; next }
      /^\[/ && p { p=0 }
      p && $0 !~ /^[[:space:]]*(#.*)?$/ { found=1; exit }
      END { exit(found ? 0 : 1) }
    ' "$HOME/.config/mise/config.toml"; then
      has_mise_tool_entries=1
    fi
    if (( has_mise_tool_entries == 0 )); then
      if [[ -f $HOME/.config/mise/config.toml ]] && grep -qE '^\[tools\][[:space:]]*$' "$HOME/.config/mise/config.toml"; then
        local stripped_mise
        stripped_mise="$(mktemp)"
        register_temp_dir "$stripped_mise"
        awk '
          /^\[tools\][[:space:]]*$/ { p=1; next }
          /^\[/ && p { p=0 }
          !p { print }
        ' "$HOME/.config/mise/config.toml" >"$stripped_mise"
        mv "$stripped_mise" "$HOME/.config/mise/config.toml"
      fi
      printf '\n%s\n' "$mise_tools" >>"$HOME/.config/mise/config.toml"
    fi
  fi

  ln -snf "$HOME/.config/tmux/tmux.conf" "$HOME/.tmux.conf"

  backup_path "$HOME/.bashrc"
  backup_path "$HOME/.bash_profile"
  backup_path "$HOME/.inputrc"

  cat >"$HOME/.bashrc" <<'BASHRC'
# If not running interactively, do nothing.
[[ $- != *i* ]] && return

source ~/.config/shell/all
source ~/.config/shell/devbox-server

# Debian and Ubuntu package fzf shell integration lives in a different path
# from Arch's, which is the location checked by Omadots.
[[ -f /usr/share/doc/fzf/examples/completion.bash ]] && source /usr/share/doc/fzf/examples/completion.bash
[[ -f /usr/share/doc/fzf/examples/key-bindings.bash ]] && source /usr/share/doc/fzf/examples/key-bindings.bash

[[ -r $HOME/.config/devbox/startup.sh ]] && source "$HOME/.config/devbox/startup.sh"
BASHRC
  echo '. ~/.bashrc' >"$HOME/.bash_profile"
  ln -snf "$HOME/.config/shell/inputrc" "$HOME/.inputrc"

  if [[ -n $git_name ]]; then
    git config --file "$HOME/.gitconfig" user.name "$git_name"
  fi
  if [[ -n $git_email ]]; then
    git config --file "$HOME/.gitconfig" user.email "$git_email"
  fi

  if [[ -z $(git config --file "$HOME/.gitconfig" --get core.pager 2>/dev/null || true) ]]; then
    git config --file "$HOME/.gitconfig" core.pager delta
    git config --file "$HOME/.gitconfig" interactive.diffFilter "delta --color-only"
    git config --file "$HOME/.gitconfig" delta.navigate true
    git config --file "$HOME/.gitconfig" merge.conflictStyle zdiff3
  fi

  rm -rf "$temp_dir"
}

install_devbox_editor_configs() {
  local plugins_dir="$REPO_ROOT/configs/nvim/plugins"
  local config_dir="$REPO_ROOT/configs/nvim/config"
  local file

  mkdir -p "$HOME/.config/nvim/lua/plugins" "$HOME/.config/nvim/lua/config" "$HOME/.config/nvim/plugin/after" "$HOME/.config/lazygit"
  for file in "$plugins_dir"/*.lua; do
    install_managed_file "$file" "$HOME/.config/nvim/lua/plugins/${file##*/}"
  done

  for file in "$config_dir"/*.lua; do
    install_managed_file "$file" "$HOME/.config/nvim/lua/config/${file##*/}"
  done

  install_managed_file "$REPO_ROOT/configs/nvim/plugin/after/transparency.lua" \
    "$HOME/.config/nvim/plugin/after/transparency.lua"

  install_managed_file "$REPO_ROOT/configs/lazygit/config.yml" \
    "$HOME/.config/lazygit/config.yml"
}
