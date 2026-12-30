#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=bin/devbox-sub/common.sh
source "$DEVBOX_PATH/bin/devbox-sub/common.sh"

confirm_action "Fetch the latest DevBox from GitHub, upgrade system APT packages, and update global mise tools?" || exit 0
export DEVBOX_DIR="${DEVBOX_DIR:-$DEVBOX_PATH}"
exec "$DEVBOX_PATH/bootstrap.sh"
