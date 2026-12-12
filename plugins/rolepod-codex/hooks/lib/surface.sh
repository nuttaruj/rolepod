#!/bin/bash
# Surface resolver: local | cloud | off. Sourced by session-start.sh only; the
# result is stored with the session profile and never re-resolved.

# rolepod_surface_resolve <rolepod_config.py mode output>
# First match wins: env ROLEPOD_SURFACE, the config `surface` key (project, then
# global; read by the reader as surface-config= / surface-invalid= lines),
# CLAUDE_CODE_REMOTE=true -> cloud, else local. An invalid value warns once on
# stderr and falls through. Sets ROLEPOD_RESOLVED_SURFACE, and
# ROLEPOD_SURFACE_WARNINGS (one line per warning) for SessionStart's context:
# Claude Code never shows a hook's stderr on exit 0.
_rolepod_surface_warn() {
  echo "$1" >&2
  ROLEPOD_SURFACE_WARNINGS="${ROLEPOD_SURFACE_WARNINGS:+$ROLEPOD_SURFACE_WARNINGS
}$1"
}

rolepod_surface_resolve() {
  local resolved=${1:-} line cfg=""
  ROLEPOD_RESOLVED_SURFACE=local
  ROLEPOD_SURFACE_WARNINGS=""
  if [ -n "${ROLEPOD_SURFACE:-}" ]; then
    case "$ROLEPOD_SURFACE" in
      local|cloud|off) ROLEPOD_RESOLVED_SURFACE=$ROLEPOD_SURFACE; return 0 ;;
      *) _rolepod_surface_warn "rolepod: ROLEPOD_SURFACE is not local|cloud|off; ignored" ;;
    esac
  fi
  while IFS= read -r line; do
    case "$line" in
      surface-config=local|surface-config=cloud|surface-config=off) cfg=${line#surface-config=} ;;
      surface-invalid=*) line=${line#surface-invalid=}; _rolepod_surface_warn "rolepod: ${line%%:*} config surface '${line#*:}' is not local|cloud|off; ignored" ;;
    esac
  done <<< "$resolved"
  if [ -n "$cfg" ]; then ROLEPOD_RESOLVED_SURFACE=$cfg; return 0; fi
  if [ "${CLAUDE_CODE_REMOTE:-}" = true ]; then ROLEPOD_RESOLVED_SURFACE=cloud; fi
  return 0
}
