#!/usr/bin/env bash
# Static smoke test — the SessionStart always-on hook.
#
# Proves the SessionStart always-on hook works end-to-end:
#   - hooks/always-on-loader.sh emits valid JSON SessionStart additionalContext
#   - the judgment-core content file exists and is non-empty
#   - adapters/claude/hooks.json wires the loader into the SessionStart array
#
# Run directly: bash tests/static/always-on-hook.sh
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# Exercise the SHIPPED artifact: the rendered plugin tree. hooks/always-on-core
# is a .md.tmpl source ({{INCLUDE}} unresolved) — the loader reads the rendered
# always-on-core.md next to it, which here is the committed plugin copy.
HOOK="$REPO_DIR/plugins/rolepod/hooks/always-on-loader.sh"
CORE="$REPO_DIR/plugins/rolepod/hooks/always-on-core.md"
HOOKS_JSON="$REPO_DIR/adapters/claude/hooks.json"

fail=0
pass() { echo "  ✓ $1"; }
bad()  { echo "  ✗ $1"; fail=$((fail + 1)); }

echo "always-on-hook:"
unset ROLEPOD_SESSION_SURFACE   # the cases below set it per call

# 1. Hook emits valid JSON with the SessionStart additionalContext shape
#    (a missing hook or empty core file fails here too — bash "$HOOK" then
#    emits nothing and the JSON parse below fails).
if [ -f "$HOOK" ]; then
  OUT=$(echo '{}' | bash "$HOOK" 2>/dev/null || echo "")
  if printf '%s' "$OUT" | python3 -c '
import sys, json
d = json.load(sys.stdin)
o = d["hookSpecificOutput"]
assert o["hookEventName"] == "SessionStart", "wrong hookEventName"
assert o["additionalContext"].strip(), "empty additionalContext"
' 2>/dev/null; then
    pass "emits valid SessionStart additionalContext JSON"
  else
    bad "did not emit valid SessionStart additionalContext JSON"
  fi

  # 3. Round-trip: additionalContext is the core file byte-for-byte (UTF-8
  #     emitted raw, not \uXXXX-escaped — v2.83.1 saved 153 B of budget), and
  #     the emission does not depend on the hook shell's locale.
  if printf '%s' "$OUT" | python3 -c '
import sys, json
d = json.load(sys.stdin)
assert d["hookSpecificOutput"]["additionalContext"] == open(sys.argv[1], encoding="utf-8").read(), "context != core file"
' "$CORE" 2>/dev/null && ! printf '%s' "$OUT" | grep -q '\\u20'; then
    pass "additionalContext round-trips to the core file with raw UTF-8"
  else
    bad "additionalContext is mangled or \\u-escaped"
  fi
  OUT_C=$(echo '{}' | LC_ALL=C LANG=C bash "$HOOK" 2>/dev/null || echo "")
  if [ "$OUT_C" = "$OUT" ]; then
    pass "identical payload under LC_ALL=C"
  else
    bad "payload differs under LC_ALL=C (locale-dependent emission)"
  fi
else
  bad "plugins/rolepod/hooks/always-on-loader.sh missing"
fi

# 5. Surface: cloud → the short cloud core (host rules win, repo-code scope,
#    role from the host, under ~2,500 chars); off → no output; local → the full core.
CLOUD_CORE="$REPO_DIR/plugins/rolepod/hooks/always-on-core-cloud.md"
if [ -f "$HOOK" ] && [ -f "$CLOUD_CORE" ]; then
  OUT_CL=$(echo '{}' | ROLEPOD_SESSION_SURFACE=cloud bash "$HOOK" 2>/dev/null || echo "")
  if printf '%s' "$OUT_CL" | python3 -c '
import sys, json
c = json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"]
assert c == open(sys.argv[1], encoding="utf-8").read()
assert len(c) <= 2500, len(c)
for need in ("## Precedence", "the host wins", "## Scope", "git repo", "## Role", "Coordinator", "REVIEW NEEDED"):
    assert need in c, need
' "$CLOUD_CORE" 2>/dev/null; then
    pass "cloud surface emits the cloud core (<= 2500 chars: precedence, scope, role, review)"
  else
    bad "cloud surface did not emit the cloud core"
  fi
  OUT_OFF=$(echo '{}' | ROLEPOD_SESSION_SURFACE=off bash "$HOOK" 2>/dev/null || echo "x")
  [ -z "$OUT_OFF" ] && pass "off surface emits nothing" || bad "off surface emitted: ${OUT_OFF:0:80}"
  OUT_LO=$(echo '{}' | ROLEPOD_SESSION_SURFACE=local bash "$HOOK" 2>/dev/null || echo "")
  [ "$OUT_LO" = "$OUT" ] && pass "local surface emits the full core, same bytes as unset" || bad "local surface payload differs from unset"
else
  bad "cloud core missing: $CLOUD_CORE"
fi

# 4. hooks.json wires the loader into the SessionStart array.
if [ -f "$HOOKS_JSON" ]; then
  if python3 -c '
import sys, json
d = json.load(open(sys.argv[1]))
ss = d["hooks"]["SessionStart"]
cmds = [h["command"] for grp in ss for h in grp["hooks"]]
assert len(cmds) == 1 and "session-start.sh" in cmds[0], "combined startup not wired"
' "$HOOKS_JSON" 2>/dev/null; then
    pass "hooks.json SessionStart array wires session-start.sh"
  else
    bad "hooks.json SessionStart array does not wire session-start.sh"
  fi
else
  bad "adapters/claude/hooks.json missing"
fi

echo
if [ "$fail" -eq 0 ]; then
  echo "always-on-hook: pass"
  exit 0
else
  echo "always-on-hook: FAIL ($fail)"
  exit 1
fi
