#!/bin/bash
# Session profile snapshot bridge. Runtime consumers do not invoke Python or
# reread config; only the SessionStart capture entry writes a profile. One
# exception: a profile stored `pending` (a cloud session started outside a git
# repo) is upgraded once by the first load inside a repo, which runs the reader
# there (rolepod_session_profile_upgrade).

rolepod_session_id_from_input() {
  local json=${1:-}
  ROLEPOD_SESSION_ID=""
  if [[ "$json" =~ \"(session_id|sessionId|conversation_id|conversationId)\"[[:space:]]*:[[:space:]]*\"([A-Za-z0-9][A-Za-z0-9_.:-]{0,127})\" ]]; then
    ROLEPOD_SESSION_ID=${BASH_REMATCH[2]}
  fi
}

rolepod_session_cwd_from_input() {
  local json=${1:-}
  ROLEPOD_INPUT_CWD=""
  if [[ "$json" =~ \"cwd\"[[:space:]]*:[[:space:]]*\"([^\"\\]*)\" ]]; then
    ROLEPOD_INPUT_CWD=${BASH_REMATCH[1]}
  fi
}

rolepod_session_profile_path() {
  local cli=${1:-} sid=${2:-}
  [[ "$cli" =~ ^(claude|codex|cursor|antigravity|opencode)$ ]] || return 1
  [[ "$sid" =~ ^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$ ]] || return 1
  printf '%s/.rolepod/session-profiles/%s/%s.mode' "${HOME:-/nonexistent}" "$cli" "$sid"
}

rolepod_session_profile_apply() {
  local mode=${1:-lite} source=${2:-uncaptured} surface=${3-${ROLEPOD_SESSION_SURFACE:-local}}
  case "$mode" in lite|standard|full) ;; *) mode=lite; source=uncaptured ;; esac
  case "$source" in project|global|default|uncaptured) ;; *) source=uncaptured ;; esac
  case "$surface" in local|cloud|off) ;; *) surface=local ;; esac
  ROLEPOD_SESSION_MODE=$mode
  ROLEPOD_SESSION_SOURCE=$source
  ROLEPOD_SESSION_SURFACE=$surface
  export ROLEPOD_SESSION_MODE ROLEPOD_SESSION_SOURCE ROLEPOD_SESSION_SURFACE
}

# rolepod_gate_action <gate-id> -> deny|warn|silent for the session mode.
# Unknown mode -> lite; unknown gate -> silent. Pure bash, no python.
rolepod_gate_action() {
  local gate=${1:-} mode=${ROLEPOD_SESSION_MODE:-lite}
  case "$mode" in lite|standard|full) ;; *) mode=lite ;; esac
  case "$gate" in
    private-docs|subagent-ship|cannot-wait|collision)
      echo deny ;;
    bare-fanout|strong-fanout|bare-writer)   # the fleet gates: a warning on the cloud surface (owner decision 2026-12-12)
      case "${ROLEPOD_SESSION_SURFACE:-local}" in cloud) echo warn ;; *) echo deny ;; esac ;;
    scope-generic|scope-bare-workflow|scope-test-role|scope-readonly-role)
      case "$mode" in lite) echo warn ;; *) echo deny ;; esac ;;
    risk-no-test)
      case "$mode" in full) echo deny ;; *) echo warn ;; esac ;;
    code-no-test)
      case "$mode" in full) echo deny ;; *) echo silent ;; esac ;;
    *) echo silent ;;
  esac
}

rolepod_session_profile_store() {
  local cli=${1:-} sid=${2:-} mode=${3:-standard} source=${4:-uncaptured} surface=${5:-local} pending=${6:-} path dir tmp
  path=$(rolepod_session_profile_path "$cli" "$sid") || return 1
  case "$mode" in lite|standard|full) ;; *) return 1 ;; esac
  case "$source" in project|global|default|uncaptured) ;; *) source=uncaptured ;; esac
  case "$surface" in local|cloud|off) ;; *) surface=local ;; esac
  dir=${path%/*}
  (umask 077; mkdir -p "$dir" && chmod 700 "${dir%/*}" "$dir") 2>/dev/null || return 1
  tmp="$dir/.${sid}.$$.tmp"
  (umask 077; { printf '%s\n%s\n%s\n' "$mode" "$source" "$surface"; if [ -n "$pending" ]; then printf 'pending\n'; fi; } > "$tmp" \
    && chmod 600 "$tmp" && mv -f "$tmp" "$path") 2>/dev/null || { rm -f "$tmp" 2>/dev/null || true; return 1; }
  return 0
}

# A cloud session that started outside a git repo stores its profile with a 4th
# line `pending`: the mode came from the global file only. The first load whose
# cwd (hook input, else $PWD) is inside a git repo re-reads that repo's
# `.rolepod/config.json` once and rewrites the profile without the marker
# (the repo has no config → the global mode stays). The surface is resolved again
# from the same reader output (env ROLEPOD_SURFACE, then the repo's `surface`, then
# the global one, then CLAUDE_CODE_REMOTE): a repo that sets `surface: local` or
# `off` takes effect from that hook on; the always-on text loaded at start stays.
# Still outside → stays pending.
# rolepod_git_root <dir> → prints the nearest ancestor holding .git (the reader's
# own test, no git spawn); returns 1 outside any repo.
rolepod_git_root() {
  local d=${1:-}
  [ -n "$d" ] && d=$(cd "$d" 2>/dev/null && pwd -P) || return 1
  while :; do
    [ -e "$d/.git" ] && { printf '%s\n' "$d"; return 0; }
    [ "$d" = / ] || [ -z "$d" ] && return 1
    d=${d%/*}; [ -n "$d" ] || d=/
  done
}

rolepod_session_profile_upgrade() {
  local json=${1:-} cli=${2:-} sid=${3:-} mode=${4:-lite} source=${5:-uncaptured} surface=${6:-local} root reader out line
  rolepod_session_cwd_from_input "$json"
  root=$(rolepod_git_root "${ROLEPOD_INPUT_CWD:-$PWD}") || return 1
  reader="${BASH_SOURCE[0]%/*}/rolepod_config.py"
  [ -f "$reader" ] || return 1
  out=$(cd "$root" && ROLEPOD_PROJECT_ROOT="$root" python3 -I "$reader" mode 2>/dev/null) || return 1
  if [ -f "${BASH_SOURCE[0]%/*}/surface.sh" ]; then
    # shellcheck source=/dev/null
    . "${BASH_SOURCE[0]%/*}/surface.sh"
    rolepod_surface_resolve "$out" 2>/dev/null
    surface=${ROLEPOD_RESOLVED_SURFACE:-$surface}
  fi
  if [[ $'\n'"$out"$'\n' == *$'\n'source=project$'\n'* ]]; then
    while IFS= read -r line; do
      case "$line" in mode=lite|mode=standard|mode=full) mode=${line#mode=} ;; esac
    done <<< "$out"
    source=project
  fi
  rolepod_session_profile_store "$cli" "$sid" "$mode" "$source" "$surface" || return 1
  ROLEPOD_UPGRADED_MODE=$mode ROLEPOD_UPGRADED_SOURCE=$source ROLEPOD_UPGRADED_SURFACE=$surface
  return 0
}

# Shell entry points with no CLI named (workflow-mode, plan-lint):
# when a captured profile exists for the native session id of Claude Code or
# Codex, set ROLEPOD_SESSION_CLI / ROLEPOD_SESSION_ID (shell vars, not exported).
rolepod_session_native_profile() {
  local pair path
  for pair in "claude:${CLAUDE_CODE_SESSION_ID:-}" "codex:${CODEX_THREAD_ID:-}"; do
    path=$(rolepod_session_profile_path "${pair%%:*}" "${pair#*:}" 2>/dev/null) || continue
    if [[ -f "$path" ]]; then ROLEPOD_SESSION_CLI=${pair%%:*}; ROLEPOD_SESSION_ID=${pair#*:}; return 0; fi
  done
  return 1
}

rolepod_session_profile_load() {
  local json=${1:-} cli=${2:-${ROLEPOD_SESSION_CLI:-unknown}} sid path mode source surface pending native_id=${ROLEPOD_SESSION_ID:-}
  if [[ "$cli" = unknown || -z "$cli" ]]; then
    if [[ -n "${CLAUDE_PLUGIN_ROOT:-}" ]]; then cli=claude
    elif [[ "${CODEX_THREAD_ID:-}" =~ ^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$ ]]; then cli=codex
    fi
  fi
  mode=${ROLEPOD_SESSION_MODE:-}
  source=${ROLEPOD_SESSION_SOURCE:-}
  case "$mode" in lite|standard|full)
    rolepod_session_profile_apply "$mode" "${source:-uncaptured}" "${ROLEPOD_SESSION_SURFACE:-local}"
    ROLEPOD_PROFILE_FOUND=1
    return 0
  esac
  rolepod_session_id_from_input "$json"
  sid=$ROLEPOD_SESSION_ID
  if [[ -z "$sid" && -n "$native_id" && "$native_id" =~ ^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$ ]]; then sid=$native_id; fi
  if [[ -z "$sid" && "$cli" = claude && "${CLAUDE_CODE_SESSION_ID:-}" =~ ^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$ ]]; then sid=$CLAUDE_CODE_SESSION_ID; fi
  if [[ -z "$sid" && "$cli" = codex && "${CODEX_THREAD_ID:-}" =~ ^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$ ]]; then sid=$CODEX_THREAD_ID; fi
  path=$(rolepod_session_profile_path "$cli" "$sid" 2>/dev/null || true)
  if [[ -n "$path" && -f "$path" ]]; then
    {
      IFS= read -r mode || true
      IFS= read -r source || true
      IFS= read -r surface || true
      IFS= read -r pending || true
    } < "$path"
    if [[ "$pending" = pending ]] && rolepod_session_profile_upgrade "$json" "$cli" "$sid" "$mode" "$source" "$surface"; then
      mode=$ROLEPOD_UPGRADED_MODE source=$ROLEPOD_UPGRADED_SOURCE surface=$ROLEPOD_UPGRADED_SURFACE
    fi
    rolepod_session_profile_apply "$mode" "$source" "$surface"
    ROLEPOD_PROFILE_FOUND=1
    return 0
  fi
  rolepod_session_profile_apply lite uncaptured local
  ROLEPOD_PROFILE_FOUND=0
}
