#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=bin/devbox-sub/common.sh
source "$DEVBOX_PATH/bin/devbox-sub/common.sh"

setup_bin="$(resolve_devbox_setup)"
exec "$setup_bin" startup "$@"
