#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=bin/devbox-sub/common.sh
source "$DEVBOX_PATH/bin/devbox-sub/common.sh"

usage() {
  cat <<'USAGE'
Usage: devbox update [options]

Fetch the latest DevBox release, run migrations, upgrade APT packages, refresh
managed configs, and upgrade global mise tools.

Options:
  --dry-run    Preview update actions without fetching or changing files
  -y, --yes    Skip confirmation prompt
  -h, --help   Show help
USAGE
}

skip_confirm=0
dry_run=0
while (( $# > 0 )); do
  case "$1" in
    --dry-run) dry_run=1; shift ;;
    -y|--yes) skip_confirm=1; shift ;;
    -h|--help|help) usage; exit 0 ;;
    *)
      echo "devbox update: unknown option '$1'" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if (( dry_run == 1 )); then
  exec "$DEVBOX_PATH/install.sh" --dry-run
fi

if (( skip_confirm == 0 )); then
  confirm_action "Fetch the latest DevBox from GitHub, upgrade system APT packages, and update global mise tools?" || exit 0
fi
export DEVBOX_DIR="${DEVBOX_DIR:-$DEVBOX_PATH}"
exec "$DEVBOX_PATH/bootstrap.sh"
