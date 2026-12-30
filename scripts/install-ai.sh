#!/usr/bin/env bash
install_ai() {
  local -a selected=()
  if [[ ${DEVBOX_SELECTED_AI_TOOLS+x} == "x" ]]; then
    if [[ -n $DEVBOX_SELECTED_AI_TOOLS ]]; then
      local normalized=""
      normalized="$(normalize_ai_tools_csv "$DEVBOX_SELECTED_AI_TOOLS")" || return 1
      if [[ -n $normalized ]]; then
        IFS=',' read -r -a selected <<<"$normalized"
      fi
    fi
  else
    load_devbox_config
    mapfile -t selected < <(resolve_effective_ai_tools "$DEVBOX_CFG_WITHOUT_AI" "$DEVBOX_CFG_AI_TOOLS_SET" "$DEVBOX_CFG_AI_TOOLS")
  fi

  if (( ${#selected[@]} == 0 )); then
    log "No AI CLI tools selected; skipping."
    return 0
  fi

  log "Installing selected AI and development tools through mise: ${selected[*]}"

  local -a skill_dirs=("$HOME/.agents/skills")
  local -a mise_specs=(node)
  local tool dir spec
  for tool in "${selected[@]}"; do
    while IFS= read -r dir; do
      [[ -n $dir ]] && skill_dirs+=("$dir")
    done < <(ai_tool_skill_dirs "$tool")
    spec="$(ai_tool_mise_spec "$tool")"
    mise_specs+=("$spec")
  done

  run mkdir -p "${skill_dirs[@]}"

  local mise_bin
  mise_bin="$(find_mise)"
  if [[ -z $mise_bin ]]; then
    warn "mise was not found. Skipping mise-managed tools."
    return
  fi

  run_step "Installing AI and development tools via mise (${selected[*]})" \
    "$mise_bin" use --global --yes "${mise_specs[@]}"

  warn "Authenticate each AI tool separately. No API keys are stored by this repository."
}
