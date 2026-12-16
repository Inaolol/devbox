#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

find "$ROOT" -type f -name '*.sh' -print0 | while IFS= read -r -d '' file; do
  bash -n "$file"
done
bash -n "$ROOT/scripts/devbox-setup" "$ROOT/configs/shell/devbox-server" \
  "$ROOT/configs/shell/devbox-startup" "$ROOT/bin/devbox"

if command -v shellcheck >/dev/null 2>&1; then
  find "$ROOT" -type f -name '*.sh' ! -path "$ROOT/tests/*" -print0 | xargs -0 shellcheck
  # Tests grep for literal '$' patterns and define indirect stubs; enforce warnings/errors.
  shellcheck --severity=warning "$ROOT/tests/"*.sh
  shellcheck "$ROOT/scripts/devbox-setup" "$ROOT/bin/devbox"
  shellcheck -s bash "$ROOT/configs/shell/devbox-server" "$ROOT/configs/shell/devbox-startup"
else
  echo "shellcheck not installed; syntax checks completed"
fi

if command -v luac >/dev/null 2>&1; then
  find "$ROOT/configs/nvim" -type f -name '*.lua' -print0 | xargs -0 luac -p
fi

for dead in \
  scripts/devbox-windows-vm \
  bin/devbox-sub/windows-vm.sh \
  scripts/devbox-db \
  bin/devbox-sub/databases.sh \
  scripts/install-adguard.sh \
  configs/tmux.conf \
  docs/compatibility-audit-2026-07-31.md \
  bin/devbox-sub/header.sh; do
  if [[ -e $ROOT/$dead ]]; then
    echo "Deleted file still exists: $dead" >&2
    exit 1
  fi
done

if grep -rnE 'curl[^|]*\|[[:space:]]*(ba)?sh' "$ROOT/scripts"; then
  echo "Scripts must not pipe curl directly into sh/bash" >&2
  exit 1
fi

for suite in test-lib.sh test-installer.sh test-configs.sh test-migrations.sh test-cli.sh; do
  bash "$ROOT/tests/$suite"
done

echo "All tests passed"
