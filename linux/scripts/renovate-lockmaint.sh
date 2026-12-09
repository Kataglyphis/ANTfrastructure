#!/usr/bin/env bash
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
[ -n "${_RENOVATE_LOCKMAINT_LOADED:-}" ] && return 0
_RENOVATE_LOCKMAINT_LOADED=1

# Renovate builds lockFileMaintenance and never reports it under --platform=local. See docs/dependency-updates.md#lock-file-maintenance
MAINT_TSV=""; MAINT_JOBS=(); MAINT_ROWS=(); MAINT_SKIP=(); MAINT_SEEN=()
plan_lock_maintenance() {
  local mgr file amb
  local -a saved=(${LOCK_JOBS[@]+"${LOCK_JOBS[@]}"})
  # An injected report without a config (the offline report) has no setting to read.
  [ -n "${INJECTED_CONFIG}" ] || [ -s "${RUN_LOG}" ] || return 0
  resolve_repo_config
  MAINT_TSV="$(mktemp)" || err "mktemp failed"
  rl_py lockmaint "${REPORT_JSON}" "${REPO_CFG}" > "${MAINT_TSV}" \
    || err "could not read lockFileMaintenance out of the resolved config (above)"
  # The same walk as every lock job, over candidate jobs; run_apply appends the kept ones.
  LOCK_JOBS=()
  while IFS=$'\t' read -r mgr file; do
    if [ -n "${file}" ]; then LOCK_JOBS+=("${mgr}|${file}|${LOCK_ALL}|${LOCK_ALL}"); fi
  done < "${MAINT_TSV}"
  for_each_lock maint_plan_one
  for amb in ${LOCK_AMBIGUOUS[@]+"${LOCK_AMBIGUOUS[@]}"}; do
    MAINT_SKIP+=("${amb}, so which tool owns it is not knowable")
  done
  LOCK_JOBS=(${saved[@]+"${saved[@]}"})
}

# The for_each_lock callback: one job per lock, since workspace members share the root lock.
maint_plan_one() {
  local cmd behind=""
  rl_has "$4" ${MAINT_SEEN[@]+"${MAINT_SEEN[@]}"} && return 0
  MAINT_SEEN+=("$4")
  cmd="$(maint_argv "$1" | tr '\n' ' ')"
  if [ -z "${cmd}" ]; then
    MAINT_SKIP+=("$4  ($1: no lock file maintenance command known here; refresh it by hand)")
    return 0
  fi
  MAINT_JOBS+=("${LOCK_JOB_NOW}")
  # Report only: --apply runs the upgrade itself, and a dry run there would only slow it.
  if [ "${MODE}" = report ]; then
    behind="  ($(maint_behind "$1" "${TARGET}/$3" "${4##*/}"))"
  fi
  MAINT_ROWS+=("$(printf '%-34s %s%s' "$4" "${cmd% }" "${behind}")")
}

report_lock_maintenance() {
  plan_lock_maintenance
  if [ "${#MAINT_ROWS[@]}" -gt 0 ]; then
    note ""
    note "LOCK FILE MAINTENANCE - on in the resolved config. Renovate never reports"
    note "it here, so no row above shows how far these locks are behind; the count"
    note "is each tool's own dry run, which writes no lock. --apply moves every"
    note "entry to the newest release its manifest allows:"
    printf '  %s\n' "${MAINT_ROWS[@]}"
  fi
  note_listing "NOT CARRIED - under lock file maintenance, but with no command here:" \
    -- ${MAINT_SKIP[@]+"${MAINT_SKIP[@]}"} || true
}
