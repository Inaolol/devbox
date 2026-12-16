#!/usr/bin/env bash
install_ai() {
  log "Installing Omaterm development and AI tools through mise"
  run mkdir -p \
    "$HOME/.agents/skills" \
    "$HOME/.claude/skills" \
    "$HOME/.codex/skills" \
    "$HOME/.gemini/antigravity-cli/skills" \
    "$HOME/.pi/agent/skills"

  local mise_bin
  mise_bin="$(find_mise)"
  if [[ -z $mise_bin ]]; then
    warn "mise was not found. Skipping mise-managed tools."
    return
  fi

  # Follow Omaterm's general-purpose tool set while leaving out
  # Basecamp/37signals-specific product tooling. Using mise registry names also
  # lets mise select each tool's supported release artifact.
  run_step "Installing AI and development tools via mise" \
    "$mise_bin" use --global --yes \
    node pi opencode claude-code codex antigravity-cli \
    aqua:modem-dev/hunk

  if (( ${DEVBOX_UPDATE:-0} == 1 )); then
    run_step "Upgrading AI mise tools" \
      "$mise_bin" upgrade --yes \
      node pi opencode claude-code codex antigravity-cli \
      aqua:modem-dev/hunk
  fi

  warn "Authenticate each AI tool separately. No API keys are stored by this repository."
}
