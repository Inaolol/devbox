#!/usr/bin/env bash

_collect_migrations() {
  local migration_dir="$REPO_ROOT/migrations"
  _MIGRATION_STATE_DIR="$HOME/.local/state/devbox/migrations"
  _MIGRATIONS=()

  [[ -d $migration_dir ]] || return 0
  shopt -s nullglob
  _MIGRATIONS=("$migration_dir"/*.sh)
  shopt -u nullglob
}

run_migrations() {
  local migration name
  local _MIGRATION_STATE_DIR=""
  local -a _MIGRATIONS=()
  _collect_migrations
  (( ${#_MIGRATIONS[@]} > 0 )) || return 0

  if (( ${DRY_RUN:-0} == 0 )); then
    mkdir -p "$_MIGRATION_STATE_DIR"
  fi

  for migration in "${_MIGRATIONS[@]}"; do
    name="${migration##*/}"
    [[ -e $_MIGRATION_STATE_DIR/$name ]] && continue
    log "Running migration ${name%.sh}"
    run bash "$migration"
    if (( ${DRY_RUN:-0} == 0 )); then
      touch "$_MIGRATION_STATE_DIR/$name"
    fi
  done
}

mark_migrations_applied() {
  local migration name
  (( ${DRY_RUN:-0} == 0 )) || return 0

  local _MIGRATION_STATE_DIR=""
  local -a _MIGRATIONS=()
  _collect_migrations
  (( ${#_MIGRATIONS[@]} > 0 )) || return 0

  mkdir -p "$_MIGRATION_STATE_DIR"
  for migration in "${_MIGRATIONS[@]}"; do
    name="${migration##*/}"
    [[ -e $_MIGRATION_STATE_DIR/$name ]] || touch "$_MIGRATION_STATE_DIR/$name"
  done
}
