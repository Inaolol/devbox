#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=bin/devbox-sub/common.sh
source "$DEVBOX_PATH/bin/devbox-sub/common.sh"

confirm_action "Fetch the latest DevBox from GitHub and update all managed packages?" || exit 0
exec "$DEVBOX_PATH/bootstrap.sh"
