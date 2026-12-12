#!/bin/bash
# SessionStart — inject the rolepod always-on judgment core as context.
#
# Why: a Claude Code plugin has no always-on instruction surface — a
# plugin-root CLAUDE.md is not loaded. This hook is that surface: it reads
# the judgment core shipped inside the plugin and emits it as SessionStart
# additionalContext, so rolepod's verify-first / simplicity / communication
# judgment is present every session without writing into the user's global
# ~/.claude/CLAUDE.md.
#
# The core file sits next to this script (hooks/always-on-core.md), so the
# same resolution works in-repo and in the installed plugin — no dependency
# on ${CLAUDE_PLUGIN_ROOT}.
#
# Fires on SessionStart (startup | resume | clear | compact). `/clear` wipes
# the injected core and compaction compresses it into the summary — both
# sources re-fire this loader so the full core returns verbatim, not as a
# lossy paraphrase.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Surface (session-start.sh passes ROLEPOD_SESSION_SURFACE): cloud → the short
# cloud core (host rules win, code-in-a-repo scope, role from the host); off →
# no core at all; local or unset → the full core, byte for byte.
case "${ROLEPOD_SESSION_SURFACE:-local}" in
  off) cat >/dev/null 2>&1 || true; exit 0 ;;
  cloud) CORE_FILE="$SCRIPT_DIR/always-on-core-cloud.md" ;;
  *) CORE_FILE="$SCRIPT_DIR/always-on-core.md" ;;
esac

# Drain stdin so the hook does not block; input is unused.
cat >/dev/null 2>&1 || true

[ -f "$CORE_FILE" ] || exit 0

# Size: Claude Code caps a hook's additionalContext at 10,000 characters;
# over it, the text moves to a file and Claude sees only a 2,000-char preview.
# `make doctor` keeps this payload at or under 9000 B.
# No enforcement-tier banner here: Claude is the one CLI where every deny gate
# IS mechanical — the enforcement-illusion risk the banner guards against
# exists only on CLIs that cannot deny (their always-on surfaces carry the
# tier line). `make doctor` prints Claude's tier + proves the deny paths live.
# ensure_ascii=False: the core carries ~50 non-ASCII glyphs (arrows, dashes);
# escaping each as \uXXXX costs bytes for nothing.
# Bytes are written explicitly so the locale of the hook shell cannot break it.
python3 -I -c '
import json, sys
content = open(sys.argv[1], encoding="utf-8").read()
payload = json.dumps({"hookSpecificOutput": {
    "hookEventName": "SessionStart",
    "additionalContext": content,
}}, ensure_ascii=False)
sys.stdout.buffer.write(payload.encode("utf-8") + b"\n")
' "$CORE_FILE" 2>/dev/null || echo '{}'
