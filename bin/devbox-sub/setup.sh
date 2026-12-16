#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=bin/devbox-sub/common.sh
source "$DEVBOX_PATH/bin/devbox-sub/common.sh"

setup_bin="$(resolve_devbox_setup)"

if (( $# == 0 )); then
  echo "DevBox service onboarding — connects Git, GitHub, Tailscale, SSH, and login startup."
  echo "Each step is optional; press Ctrl+C or answer no to skip the rest."
  echo
fi

exec "$setup_bin" "$@"
