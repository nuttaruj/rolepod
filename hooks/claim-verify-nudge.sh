#!/bin/bash
# UserPromptSubmit — soft nudges at the one moment before the Lead starts a
# turn: a stale route (v2.98.0), a harness auto-resume (v2.100.0), and the
# context-bloat check below. (The claim/answer-path read-first nudge that
# used to ride this same event was cut v2.163.0 — the always-on core states
# Verify-first every session already, so a per-question repeat of the same
# line was the redundant part; route nudge, auto-resume and context-bloat
# keep their own separate triggers and stay.)
#
# Soft by construction: emits additionalContext only, NEVER blocks. A pure-text
# prompt is structurally un-hookable to hard-enforce (no tool call to gate on).
# A sub-agent's prompt (agent_id set) gets no nudge.
#
# Context-bloat check (v2.49.0) — same event, no new registration. Measured on
# a real project: a 12-day session ran every turn at 350-900k tokens of
# context; each turn re-reads all of it (cache read) BEFORE doing anything —
# a 14-command grep sweep cost 31 turns × 558k = 17.3M tokens ≈ $9 at
# opus, and the Lead's own re-reads were ~90% of the project's spend. No
# hook watched it because none looked at `usage`. This one reads the last
# turn's context size from the transcript and, on crossing the line, tells the
# Lead via additionalContext (v2.119.1 — 200k per 200k bucket until then,
# picked as the long-context pricing knee; Claude 4.6+ bill the full 1M
# window at one rate, so the knee is gone, and the owner asked for one note
# at half the window, repeated only after a /compact brings the context back
# under the line and it crosses again): delegate reads to a
# rolepod-scout, and propose /compact or a fresh session to the user when the task
# is done. Lead-facing only (v2.49.1): the user-facing systemMessage was
# removed on request — a nag on every bucket is friction, and the Lead
# can raise it in its own words at a natural pause. Edge-triggered: the
# state file says "fired" while the context sits above the line and is
# removed on the first reading below it, so one crossing = one note.
# 2026-09-28 (owner decision): the line moved from 500k to 400k — the owner
# wants the compact note earlier; edge-trigger and re-arm are unchanged.
# Measured 2026-09-11 over 7 days: the hook fired 2x in one session and the
# Lead relayed "/compact" 43x, because "when the task is done" read as every
# turn's end — the line now binds the relay to THIS turn's close and forbids
# a repeat until a new context-check line arrives.
#
# v2.128.0 — one python spawn for the prompt, the context size, the session
# id, the route freshness and the auto-resume shape (lib/session_state.py
# prompt-state; was five spawns ≈ 200 ms of the hook's 471 ms).
set -euo pipefail

INPUT=$(cat 2>/dev/null || echo '{}')
SESSION_STATE="$(dirname "$0")/lib/session_state.py"
[ -f "$SESSION_STATE" ] || exit 0
# Surface (the session profile): off → silent; cloud → no context-check note,
# and no route nudge on a host envelope (a prompt that is one <tag>…</tag> element:
# a wake, a relay, a task notification) — only on a person's own words.
SURFACE=local
if [ -f "$(dirname "$0")/lib/session-mode.sh" ]; then
  . "$(dirname "$0")/lib/session-mode.sh"
  rolepod_session_profile_load "$INPUT" "${ROLEPOD_SESSION_CLI:-unknown}"
  SURFACE=${ROLEPOD_SESSION_SURFACE:-local}
fi
[ "$SURFACE" = off ] && exit 0

# "<ctx tokens> <sid|-> <has_prompt> <route stale|-> <auto> <child>" — one line;
# child = 1 when the payload carries a non-empty agent_id (a sub-agent's prompt): the hook stays silent.
STATE=$(printf '%s' "$INPUT" | python3 -I "$SESSION_STATE" prompt-state 2>/dev/null || echo "0 - 0 - 0 0")
CTX=0; SID="-"; HAS_PROMPT=0; ROUTE="-"; AUTO=0; CHILD=0
{ read -r CTX SID HAS_PROMPT ROUTE AUTO CHILD; } <<EOF || true
$STATE
EOF
# A sub-agent's prompt (payload carries a non-empty agent_id) gets no nudge.
[ "${CHILD:-0}" = "1" ] && exit 0
CTX=${CTX:-0}; [ "$SID" = "-" ] && SID=""

CTX_MSG=""
CTX_LINE=400000
STATE_DIR="$HOME/.rolepod/ctx-nudge"
if [ "$SURFACE" = cloud ]; then
  :   # the host manages context on the cloud surface: no context-check note
elif [ -n "$SID" ] && [ "$CTX" -ge "$CTX_LINE" ] 2>/dev/null; then   # no session id = no throttle = no note
  mkdir -p "$STATE_DIR" 2>/dev/null || true
  LAST=$(cat "$STATE_DIR/$SID" 2>/dev/null || echo "")
  if [ "$LAST" != "fired" ]; then   # a pre-v2.119.1 bucket number reads as "armed" — one note, then "fired"
    printf 'fired' > "$STATE_DIR/$SID" 2>/dev/null || true
    CTX_K=$((CTX / 1000))
    CTX_MSG="context-check: last turn carried ${CTX_K}k tokens of context — every turn re-reads all of it. Fix: sweeps / many-file reads → dispatch rolepod:rolepod-scout and read its report; in THIS turn's closing line tell the user once that /compact or a fresh session before the next request cuts per-turn cost (manage-context) — then never mention context again until a new context-check line arrives. Mid-plan: say it in your next progress line and keep working; never end the turn for it. "
  fi
elif [ "$CTX" -gt 0 ] 2>/dev/null && [ -n "$SID" ]; then
  # Below the line with a real reading → re-arm, so the next crossing (after
  # /compact or a fresh start) gets its one note again. 0 = unknown, not small.
  rm -f "$STATE_DIR/$SID" 2>/dev/null || true
fi

# Nothing more to gauge without a prompt.
if [ "$HAS_PROMPT" != "1" ]; then
  if [ -n "$CTX_MSG" ]; then
    ROLEPOD_HOOK_MSG="$CTX_MSG" python3 -I -c "
import json, os
print(json.dumps({'hookSpecificOutput':{'hookEventName':'UserPromptSubmit','additionalContext':os.environ.get('ROLEPOD_HOOK_MSG','')}}))
" 2>/dev/null || echo '{}'
  fi
  exit 0
fi

# Route nudge (v2.98.0): a commission-shaped prompt with no tier logged
# since the previous request. Measured: one project, 199 requests over a
# week, the router skill fired 0 times — a high-risk change to an existing
# feature went straight to build and six fix cycles drew its seam map.
# Question-shaped prompts (why/how/what, Thai question particles) are never
# commission-shaped, so they never reach this branch. Freshness = the
# newest `route` line in the repo phase-log is newer than the previous user
# prompt (transcript tail); no transcript → within 30 min. Not a git repo →
# silent. Prompt shape + freshness live in lib/route_check.py (ASCII-only
# source), called in-process by prompt-state for every prompt.
# v2.105.0: the same checker RECORDS the tier from the previous turn's assistant
# text (fallback to the Stop hook in session-lifecycle.sh), so the log fills
# itself — the manual append was measured at 0 lines in every product repo.
ROUTE_MSG=""
# Host envelope = the whole prompt is one element: it opens with <name …> (after
# blanks or escaped newlines) and ends with </name>. `<div> fix this` is a person.
_env_open='"prompt"[[:space:]]*:[[:space:]]*"([[:space:]]|\\[nrt])*(<|\\u003[cC])([a-z][a-z0-9_-]*)([[:space:]]|>|\\u003[eE]|\\[nrt])'
if [ "$SURFACE" = cloud ] && [[ "$INPUT" =~ $_env_open ]]; then
  _env_close='(<|\\u003[cC])\\?/'"${BASH_REMATCH[3]}"'(>|\\u003[eE])([[:space:]]|\\[nrt])*"'
  if [[ "$INPUT" =~ $_env_close ]]; then ROUTE=-; fi   # a host envelope, not a person's commission
fi
if [ "$ROUTE" = "stale" ]; then
  # Full ladder once per session, then a one-line reminder (v2.209). No session id = no throttle = full text.
  RSEEN="$HOME/.rolepod/route-nudge"
  if [ -n "$SID" ] && [ -f "$RSEEN/$SID" ]; then
    ROUTE_MSG="⟂ route: a commission with no tier since your last request. Fix: before the first edit, one line — Route: R<n> → <skill> · Owner <role> · <reason>; a literal follow-up → same task. "
  else
    ROUTE_MSG="⟂ route: a commission with no tier stated since your last request. Fix: before the first edit, R2 → one line: Route: R2 (one file + test) → <skill> · Owner <path role> · <reason>; R3/R4 → the full block (Tier, Routing, Reason, Skipping), a high-risk path starting at write-spec. R0 answer only · R1 trivial edit · R2 one file + test · R3 multi-file · R4 high-risk; R2-R4 → using-rolepod. The hook records it; blast radius sets the tier, not feature age. Exception: a literal follow-up inside an already-routed task → say 'same task' and continue. "
    if [ -n "$SID" ] && mkdir -p "$RSEEN" 2>/dev/null; then
      : > "$RSEEN/$SID" 2>/dev/null || true
      find "$RSEEN" -type f -mtime +14 -delete 2>/dev/null || true
    fi
  fi
fi

# Auto-resume (v2.100.0): after a usage-limit pause the harness sends
# "Please continue from where you left off" — a resume, not a user decision.
# Measured: two such prompts carried an 11-round review loop through the night.
AUTO_MSG=""
if [ "$AUTO" = "1" ]; then
  AUTO_MSG="↩ auto-resume: this prompt is the harness after a usage limit, not a user decision. Fix: the last turn ended at a question / decision brief → restate it and stop; otherwise continue the same task at the same tier — no new scope, no new review round. "
fi
if [ -n "$CTX_MSG$ROUTE_MSG$AUTO_MSG" ]; then
  # Env-passed (never interpolated) so quotes in either message cannot break the JSON.
  ROLEPOD_HOOK_MSG="${CTX_MSG}${ROUTE_MSG}${AUTO_MSG}" python3 -I -c "
import json, os
print(json.dumps({'hookSpecificOutput':{'hookEventName':'UserPromptSubmit','additionalContext':os.environ.get('ROLEPOD_HOOK_MSG','')}}))
" 2>/dev/null || echo '{}'
fi

exit 0
