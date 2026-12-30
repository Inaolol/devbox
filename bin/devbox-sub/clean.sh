#!/usr/bin/env bash
set -Eeuo pipefail

# shellcheck source=bin/devbox-sub/common.sh
source "$DEVBOX_PATH/bin/devbox-sub/common.sh"
# shellcheck source=scripts/lib.sh
source "$DEVBOX_PATH/scripts/lib.sh"

usage() {
  cat <<'USAGE'
Usage: devbox clean [options]

Reclaim disk space from unused mise versions, leftover AI CLI folders, DevBox
config backups, install logs, and APT caches.

Options:
  --all         Clean all categories
  --mise        Run 'mise prune --yes' and 'mise cache clear'
  --orphans     Remove leftover folders of AI CLIs not enabled or installed
  --backups     Remove DevBox timestamped *.backup.YYYYMMDDHHMMSS files
  --logs        Remove ~/.local/state/devbox/install.log (and install.log.1)
  --apt         Run 'sudo apt-get autoremove -y' and 'sudo apt-get clean'
  --dry-run     Preview what would be cleaned without deleting anything
  -y, --yes     Skip confirmation prompts
  -h, --help    Show help
USAGE
}

dry_run=0
skip_confirm=0
sel_mise=0
sel_orphans=0
sel_backups=0
sel_logs=0
sel_apt=0
explicit=0

while (( $# > 0 )); do
  case "$1" in
    --dry-run) dry_run=1; shift ;;
    -y|--yes) skip_confirm=1; shift ;;
    --all)
      sel_mise=1; sel_orphans=1; sel_backups=1; sel_logs=1; sel_apt=1
      explicit=1
      shift
      ;;
    --mise) sel_mise=1; explicit=1; shift ;;
    --orphans) sel_orphans=1; explicit=1; shift ;;
    --backups) sel_backups=1; explicit=1; shift ;;
    --logs) sel_logs=1; explicit=1; shift ;;
    --apt) sel_apt=1; explicit=1; shift ;;
    -h|--help|help) usage; exit 0 ;;
    *)
      echo "devbox clean: unknown option '$1'" >&2
      usage >&2
      exit 2
      ;;
  esac
done

export DRY_RUN="$dry_run"

mapfile -t orphan_paths < <(collect_orphan_ai_paths)
mapfile -t backup_paths < <(collect_devbox_backups)

log_paths=()
for log_candidate in "$HOME/.local/state/devbox/install.log" "$HOME/.local/state/devbox/install.log.1"; do
  [[ -e $log_candidate || -L $log_candidate ]] && log_paths+=("$log_candidate")
done

mise_bin="$(find_mise)"
prunable_mise=()
if [[ -n $mise_bin && -x $mise_bin ]]; then
  mapfile -t prunable_mise < <("$mise_bin" -C "$HOME" ls --prunable --no-header </dev/null 2>/dev/null || true)
fi
has_apt=0
command -v apt-get >/dev/null 2>&1 && has_apt=1

print_inventory() {
  echo "DevBox cleanup inventory:"
  if [[ -n $mise_bin ]]; then
    if (( ${#prunable_mise[@]} > 0 )); then
      echo "  mise:     ${#prunable_mise[@]} prunable version(s) + cache ($mise_bin prune --yes && cache clear)"
    else
      echo "  mise:     available ($mise_bin prune --yes && cache clear)"
    fi
  else
    echo "  mise:     not installed"
  fi
  echo "  orphans:  ${#orphan_paths[@]} leftover AI CLI path(s)"
  local p sz
  for p in "${orphan_paths[@]}"; do
    sz="$(path_human_size "$p")"
    printf '    %s (%s)\n' "$p" "$sz"
  done
  echo "  backups:  ${#backup_paths[@]} DevBox config backup file(s)"
  for p in "${backup_paths[@]}"; do
    sz="$(path_human_size "$p")"
    printf '    %s (%s)\n' "$p" "$sz"
  done
  echo "  logs:     ${#log_paths[@]} install log file(s)"
  for p in "${log_paths[@]}"; do
    sz="$(path_human_size "$p")"
    printf '    %s (%s)\n' "$p" "$sz"
  done
  if (( has_apt == 1 )); then
    echo "  apt:      available (apt-get autoremove -y && apt-get clean)"
  else
    echo "  apt:      not available"
  fi
}

if (( explicit == 0 )); then
  if (( dry_run == 1 )); then
    print_inventory
    echo
    echo "[dry-run] No files or caches were deleted."
    exit 0
  fi

  if [[ -t 0 && -t 1 ]] && command -v gum >/dev/null 2>&1; then
    options=()
    if [[ -n $mise_bin ]]; then
      if (( ${#prunable_mise[@]} > 0 )); then
        options+=("mise      ${#prunable_mise[@]} old tool version(s) + cache")
      else
        options+=("mise      Tool download cache")
      fi
    fi
    (( ${#orphan_paths[@]} > 0 )) && options+=("orphans   ${#orphan_paths[@]} leftover AI CLI folder(s) ($(paths_total_human_size "${orphan_paths[@]}"))")
    (( ${#backup_paths[@]} > 0 )) && options+=("backups   ${#backup_paths[@]} config backup(s) ($(paths_total_human_size "${backup_paths[@]}"))")
    (( ${#log_paths[@]} > 0 )) && options+=("logs      ${#log_paths[@]} install log(s) ($(paths_total_human_size "${log_paths[@]}"))")
    (( has_apt == 1 )) && options+=("apt       Unused APT packages & cache")

    if (( ${#options[@]} == 0 )); then
      echo "Nothing to clean."
      exit 0
    fi

    raw_choices=""
    gum_choose_multi raw_choices "Select what to clean (x to select [✓], Enter to confirm)" "${options[@]}" || exit 0
    while IFS= read -r line; do
      case "$line" in
        mise*) sel_mise=1 ;;
        orphans*) sel_orphans=1 ;;
        backups*) sel_backups=1 ;;
        logs*) sel_logs=1 ;;
        apt*) sel_apt=1 ;;
      esac
    done <<<"$raw_choices"
  else
    print_inventory
    echo
    echo "No categories selected. Re-run with --all or any of: --mise --orphans --backups --logs --apt"
    exit 0
  fi
fi

if (( dry_run == 0 && skip_confirm == 0 )); then
  chosen=()
  (( sel_mise == 1 )) && chosen+=(mise)
  (( sel_orphans == 1 )) && chosen+=(orphans)
  (( sel_backups == 1 )) && chosen+=(backups)
  (( sel_logs == 1 )) && chosen+=(logs)
  (( sel_apt == 1 )) && chosen+=(apt)
  (( ${#chosen[@]} > 0 )) || exit 0
  echo "  Items selected for cleanup:"
  if (( sel_mise == 1 )); then
    if [[ -n $mise_bin ]]; then
      if (( ${#prunable_mise[@]} > 0 )); then
        echo "    mise:     ${#prunable_mise[@]} old tool version(s) + cache"
      else
        echo "    mise:     tool download cache"
      fi
    else
      echo "    mise:     not installed"
    fi
  fi
  tilde='~'
  if (( sel_orphans == 1 )); then
    echo "    orphans:  ${#orphan_paths[@]} leftover AI CLI folder(s)"
    for p in "${orphan_paths[@]}"; do
      sz="$(path_human_size "$p")"
      printf '      %s (%s)\n' "${p/#"$HOME"/"$tilde"}" "$sz"
    done
  fi
  if (( sel_backups == 1 )); then
    echo "    backups:  ${#backup_paths[@]} config backup(s)"
    for p in "${backup_paths[@]}"; do
      sz="$(path_human_size "$p")"
      printf '      %s (%s)\n' "${p/#"$HOME"/"$tilde"}" "$sz"
    done
  fi
  if (( sel_logs == 1 )); then
    echo "    logs:     ${#log_paths[@]} install log(s)"
    for p in "${log_paths[@]}"; do
      sz="$(path_human_size "$p")"
      printf '      %s (%s)\n' "${p/#"$HOME"/"$tilde"}" "$sz"
    done
  fi
  if (( sel_apt == 1 )); then
    if (( has_apt == 1 )); then
      echo "    apt:      sudo apt-get autoremove -y && sudo apt-get clean"
    else
      echo "    apt:      not available"
    fi
  fi
  echo
  confirm_action "Clean selected categories (${chosen[*]})?" || exit 0
fi

if (( sel_mise == 1 )); then
  if [[ -n $mise_bin ]]; then
    if (( dry_run == 1 )); then
      echo "[dry-run] $mise_bin prune --yes"
      echo "[dry-run] $mise_bin cache clear"
    else
      "$mise_bin" prune --yes
      "$mise_bin" cache clear
    fi
  else
    echo "Skipping mise cleanup: mise not found."
  fi
fi

if (( sel_orphans == 1 )); then
  for p in "${orphan_paths[@]}"; do
    safe_rm_user_path "$p"
  done
  if (( dry_run == 0 )) && [[ -d $HOME/.gemini ]]; then
    rmdir "$HOME/.gemini" 2>/dev/null || true
  fi
  if (( dry_run == 0 )); then
    echo "Removed ${#orphan_paths[@]} orphan AI CLI path(s)."
  fi
fi

if (( sel_backups == 1 )); then
  for p in "${backup_paths[@]}"; do
    safe_rm_user_path "$p"
  done
  if (( dry_run == 0 )); then
    echo "Removed ${#backup_paths[@]} DevBox config backup file(s)."
  fi
fi

if (( sel_logs == 1 )); then
  for p in "${log_paths[@]}"; do
    safe_rm_user_path "$p"
  done
  if (( dry_run == 0 )); then
    echo "Removed ${#log_paths[@]} install log file(s)."
  fi
fi

if (( sel_apt == 1 )); then
  if (( has_apt == 1 )); then
    if (( dry_run == 1 )); then
      echo "[dry-run] sudo apt-get autoremove -y"
      echo "[dry-run] sudo apt-get clean"
    else
      sudo apt-get autoremove -y
      sudo apt-get clean
    fi
  else
    echo "Skipping APT cleanup: apt-get not available."
  fi
fi
