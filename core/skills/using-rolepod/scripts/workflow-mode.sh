#!/bin/bash
# Public shell entry point; captured session profile wins, then workflow.mode resolver.
# Usage: workflow-mode.sh [--source | --surface]
#   --surface prints local|cloud|off: the captured profile's surface, else
#   surface.sh resolves it (ROLEPOD_SURFACE, config `surface`, CLAUDE_CODE_REMOTE).
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
# Only the source layout (core/skills/using-rolepod/scripts) may fall back to its own hooks/lib; a skills-only copy never climbs out.
ROOT=""
case "$HERE" in */core/skills/using-rolepod/scripts) ROOT=$(cd "$HERE/../../../.." && pwd) ;; esac
READER="$HERE/rolepod_config.py"
if [ ! -f "$READER" ] && [ -n "$ROOT" ]; then READER="$ROOT/hooks/lib/rolepod_config.py"; fi

source_flag=0 surface_flag=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --source) source_flag=1; shift ;;
    --surface) surface_flag=1; shift ;;
    *) echo "workflow-mode: unknown argument: $1" >&2; exit 2 ;;
  esac
done

mode=${ROLEPOD_SESSION_MODE:-}
source=${ROLEPOD_SESSION_SOURCE:-}
if [[ ! "$mode" =~ ^(lite|standard|full)$ ]]; then
  CLI=${ROLEPOD_SESSION_CLI:-}
  SESSION_MODE="$HERE/session-mode.sh"
  if [ ! -f "$SESSION_MODE" ] && [ -n "$ROOT" ]; then SESSION_MODE="$ROOT/hooks/lib/session-mode.sh"; fi
  if [ -f "$SESSION_MODE" ]; then . "$SESSION_MODE" 2>/dev/null || true
  else echo "workflow-mode: session-mode.sh is missing beside this script — the session profile is skipped, config decides (reinstall the using-rolepod skill)" >&2; fi
  # No CLI named: the native session id of Claude Code / Codex finds the profile.
  if [ -z "$CLI" ] && type rolepod_session_native_profile >/dev/null 2>&1 && rolepod_session_native_profile; then
    CLI=$ROLEPOD_SESSION_CLI
  fi
  if [ -n "$CLI" ] && type rolepod_session_profile_load >/dev/null 2>&1; then
    rolepod_session_profile_load "${ROLEPOD_HOOK_INPUT:-}" "$CLI"
    mode=$ROLEPOD_SESSION_MODE source=$ROLEPOD_SESSION_SOURCE
    # No stored profile → its `local` is a placeholder: --surface resolves below.
    if [ "${ROLEPOD_PROFILE_FOUND:-1}" = 0 ]; then unset ROLEPOD_SESSION_SURFACE; fi
  fi
fi
out=""
if [[ ! "$mode" =~ ^(lite|standard|full)$ ]]; then
  if [ -f "$READER" ]; then out=$(python3 -I "$READER" mode || true)
  else echo "workflow-mode: rolepod_config.py is missing beside this script — mode falls back to lite (reinstall the using-rolepod skill)" >&2; fi
  mode=$(printf '%s\n' "$out" | awk -F= '$1 == "mode" {print $2}')
  source=$(printf '%s\n' "$out" | awk -F= '$1 == "source" {print $2}')
fi
case "$mode" in lite|standard|full) ;; *) mode=lite ;; esac
case "$source" in project|global|default|uncaptured) ;; *) source=default ;; esac
if [ "$surface_flag" = 1 ]; then
  surface=${ROLEPOD_SESSION_SURFACE:-}
  case "$surface" in local|cloud|off) ;; *)
    SURFACE_LIB="$HERE/surface.sh"
    if [ ! -f "$SURFACE_LIB" ] && [ -n "$ROOT" ]; then SURFACE_LIB="$ROOT/hooks/lib/surface.sh"; fi
    surface=local
    if [ -f "$SURFACE_LIB" ]; then
      . "$SURFACE_LIB"
      if [ -z "$out" ] && [ -f "$READER" ]; then out=$(python3 -I "$READER" mode || true); fi
      rolepod_surface_resolve "$out"; surface=$ROLEPOD_RESOLVED_SURFACE
    else echo "workflow-mode: surface.sh is missing beside this script — surface falls back to local (reinstall the using-rolepod skill)" >&2; fi ;;
  esac
  echo "$surface"
elif [ "$source_flag" = 1 ]; then echo "$mode ($source)"; else echo "$mode"; fi
