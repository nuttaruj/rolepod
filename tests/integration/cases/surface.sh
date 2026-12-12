#!/bin/bash
# surface — SessionStart resolves surface = local|cloud|off (env ROLEPOD_SURFACE,
# config `surface`, CLAUDE_CODE_REMOTE=true, else local), stores it as the 3rd
# profile line, shows it on cloud/off only, and never re-resolves it on compact
# or --reuse. Local output stays byte-identical to the base release.
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
HOOKS="$ROOT/hooks"
BASE_SHA=71699341
fail=0
ok()  { echo "  ✓ $1"; }
bad() { echo "  ✗ $1"; fail=$((fail+1)); }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/proj/.git" "$TMP/plugin/.claude-plugin"

# A hooks tree beside a plugin.json, as in the shipped plugin.
cp -R "$HOOKS" "$TMP/plugin/hooks"
printf '{"name":"rolepod","version":"9.8.7"}\n' > "$TMP/plugin/.claude-plugin/plugin.json"
PH="$TMP/plugin/hooks"

# An ambient value must not leak in; each case sets what it needs with env.
unset CLAUDE_CODE_REMOTE ROLEPOD_SURFACE ROLEPOD_SESSION_MODE ROLEPOD_SESSION_SOURCE ROLEPOD_SESSION_SURFACE ROLEPOD_REVIEW_AT CLAUDE_CODE_SESSION_ID

new_home() { mktemp -d "$TMP/h.XXXXXX"; }
ctx() { python3 -I -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"].split("\n")[0])'; }
prof() { cat "$1/.rolepod/session-profiles/claude/$2.mode"; }
inp() { printf '{"cwd":"%s","session_id":"%s","source":"%s"}' "$TMP/proj" "$1" "${2:-startup}"; }
surf_of() { prof "$1" "$2" | sed -n '3p'; }

echo "== resolution order =="
H=$(new_home)
printf '%s' "$(inp s1)" | (cd "$TMP/proj" && HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>&1)
[ "$(surf_of "$H" s1)" = local ] && ok "default is local" || bad "default surface: $(surf_of "$H" s1)"

H=$(new_home)
printf '%s' "$(inp s2)" | (cd "$TMP/proj" && env -u ROLEPOD_SURFACE CLAUDE_CODE_REMOTE=true HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>&1)
[ "$(surf_of "$H" s2)" = cloud ] && ok "CLAUDE_CODE_REMOTE=true -> cloud" || bad "remote: $(surf_of "$H" s2)"

H=$(new_home); mkdir -p "$H/.rolepod"; printf '{"workflow":{"mode":"lite"},"surface":"off"}' > "$H/.rolepod/config.json"
printf '%s' "$(inp s3)" | (cd "$TMP/proj" && env -u ROLEPOD_SURFACE CLAUDE_CODE_REMOTE=true HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>&1)
[ "$(surf_of "$H" s3)" = off ] && ok "global config beats CLAUDE_CODE_REMOTE" || bad "global config: $(surf_of "$H" s3)"

mkdir -p "$TMP/proj/.rolepod"; printf '{"surface":"local"}' > "$TMP/proj/.rolepod/config.json"
H2=$(new_home); mkdir -p "$H2/.rolepod"; printf '{"workflow":{"mode":"lite"},"surface":"off"}' > "$H2/.rolepod/config.json"
printf '%s' "$(inp s4)" | (cd "$TMP/proj" && env -u ROLEPOD_SURFACE CLAUDE_CODE_REMOTE=true HOME="$H2" bash "$PH/session-start.sh" --cli claude >/dev/null 2>&1)
[ "$(surf_of "$H2" s4)" = local ] && ok "project config beats global config" || bad "project config: $(surf_of "$H2" s4)"

printf '%s' "$(inp s5)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=cloud CLAUDE_CODE_REMOTE=true HOME="$H2" bash "$PH/session-start.sh" --cli claude >/dev/null 2>&1)
[ "$(surf_of "$H2" s5)" = cloud ] && ok "env beats config" || bad "env: $(surf_of "$H2" s5)"

printf '%s' "$(inp s6)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=off HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>&1)
[ "$(surf_of "$H" s6)" = off ] && ok "env off" || bad "env off: $(surf_of "$H" s6)"
rm -rf "$TMP/proj/.rolepod"

echo "== invalid values warn once and fall through =="
H=$(new_home)
printf '%s' "$(inp s7)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=bogus CLAUDE_CODE_REMOTE=true HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>"$TMP/e7")
n=$(grep -c 'ROLEPOD_SURFACE' "$TMP/e7")
{ [ "$(surf_of "$H" s7)" = cloud ] && [ "$n" = 1 ]; } && ok "invalid env warns once, falls to CLAUDE_CODE_REMOTE" || bad "invalid env: surf=$(surf_of "$H" s7) warns=$n"

H=$(new_home); mkdir -p "$H/.rolepod"; printf '{"workflow":{"mode":"lite"},"surface":"mars"}' > "$H/.rolepod/config.json"
printf '%s' "$(inp s8)" | (cd "$TMP/proj" && env -u ROLEPOD_SURFACE -u CLAUDE_CODE_REMOTE HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>"$TMP/e8")
n=$(grep -c "config surface 'mars'" "$TMP/e8")
{ [ "$(surf_of "$H" s8)" = local ] && [ "$n" = 1 ]; } && ok "invalid config warns once, falls to local" || bad "invalid config: surf=$(surf_of "$H" s8) warns=$n"

mkdir -p "$TMP/proj/.rolepod"; printf '{"surface":"mars"}' > "$TMP/proj/.rolepod/config.json"
H=$(new_home); mkdir -p "$H/.rolepod"; printf '{"workflow":{"mode":"lite"},"surface":"off"}' > "$H/.rolepod/config.json"
printf '%s' "$(inp s9)" | (cd "$TMP/proj" && env -u ROLEPOD_SURFACE -u CLAUDE_CODE_REMOTE HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>"$TMP/e9")
{ [ "$(surf_of "$H" s9)" = off ] && grep -q "project config surface 'mars'" "$TMP/e9"; } && ok "invalid project config falls through to the global value" || bad "project invalid: surf=$(surf_of "$H" s9)"
rm -rf "$TMP/proj/.rolepod"

echo "== invalid-value warnings reach Claude's context (stderr is hidden on exit 0) =="
full() { python3 -I -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])'; }
H=$(new_home); mkdir -p "$H/.rolepod"; printf '{"workflow":{"mode":"lite"},"surface":"mars"}' > "$H/.rolepod/config.json"
out=$(printf '%s' "$(inp w1)" | (cd "$TMP/proj" && env -u ROLEPOD_SURFACE -u CLAUDE_CODE_REMOTE HOME="$H" bash "$PH/session-start.sh" --cli claude 2>/dev/null) | full)
n=$(printf '%s\n' "$out" | grep -c "global config surface 'mars' is not local|cloud|off; ignored")
[ "$n" = 1 ] && ok "invalid config warning in additionalContext once" || bad "config warning in context: $n"
H=$(new_home)
out=$(printf '%s' "$(inp w2)" | (cd "$TMP/proj" && env -u CLAUDE_CODE_REMOTE ROLEPOD_SURFACE=bogus HOME="$H" bash "$PH/session-start.sh" --cli claude 2>/dev/null) | full)
n=$(printf '%s\n' "$out" | grep -c "ROLEPOD_SURFACE is not local|cloud|off; ignored")
[ "$n" = 1 ] && ok "invalid env warning in additionalContext once" || bad "env warning in context: $n"
out=$(printf '%s' "$(inp w3)" | (cd "$TMP/proj" && env -u ROLEPOD_SURFACE -u CLAUDE_CODE_REMOTE HOME="$H" bash "$PH/session-start.sh" --cli claude 2>/dev/null) | full)
case "$out" in *"is not local|cloud|off"*) bad "valid setup carries a warning" ;; *) ok "no invalid value, no warning text" ;; esac

echo "== local output is byte-identical to the base release =="
git -C "$ROOT" rev-parse -q --verify "$BASE_SHA^{commit}" >/dev/null 2>&1 || { echo "  . base $BASE_SHA not in this clone; byte-identical check skipped"; BASE_SHA=""; }
if [ -n "$BASE_SHA" ]; then
  mkdir -p "$TMP/base"
  git -C "$ROOT" archive "$BASE_SHA" hooks | tar -x -C "$TMP/base"
  for mode in lite full; do
    H=$(new_home); mkdir -p "$H/.rolepod"; printf '{"workflow":{"mode":"%s"}}' "$mode" > "$H/.rolepod/config.json"
    a=$(printf '%s' "$(inp b1)" | (cd "$TMP/proj" && env -u CLAUDE_CODE_REMOTE -u ROLEPOD_SURFACE HOME="$H" bash "$TMP/base/hooks/session-start.sh" --cli claude 2>/dev/null))
    b=$(printf '%s' "$(inp b1)" | (cd "$TMP/proj" && env -u CLAUDE_CODE_REMOTE -u ROLEPOD_SURFACE HOME="$H" bash "$HOOKS/session-start.sh" --cli claude 2>/dev/null))
    { [ -n "$a" ] && [ "$a" = "$b" ]; } && ok "local $mode SessionStart output identical to base" || bad "local $mode output differs from base"
  done
fi

echo "== profile line =="
H=$(new_home)
out=$(printf '%s' "$(inp p1)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=cloud HOME="$H" bash "$PH/session-start.sh" --cli claude 2>/dev/null) | ctx)
want="Active Rolepod workflow profile: lite (source: global). Surface: cloud. Plugin version: 9.8.7. This profile is fixed for this session; restart or open a new session to apply configuration changes."
[ "$out" = "$want" ] && ok "cloud line shows surface + version" || bad "cloud line: $out"
out=$(printf '%s' "$(inp p2)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=off HOME="$H" bash "$PH/session-start.sh" --cli claude 2>/dev/null) | ctx)
[ "$out" = "${want/cloud/off}" ] && ok "off line shows surface + version" || bad "off line: $out"
mkdir -p "$TMP/bare"; cp -R "$HOOKS" "$TMP/bare/hooks"
out=$(printf '%s' "$(inp p3)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=cloud HOME="$H" bash "$TMP/bare/hooks/session-start.sh" --cli claude 2>/dev/null) | ctx)
case "$out" in *"Surface: cloud. Plugin version: unknown."*) ok "no plugin.json -> version unknown" ;; *) bad "unknown version: $out" ;; esac
for kind in codex cursor; do
  mkdir -p "$TMP/$kind/.$kind-plugin"; cp -R "$HOOKS" "$TMP/$kind/hooks"
  printf '{"name":"rolepod","version":"1.2.3"}\n' > "$TMP/$kind/.$kind-plugin/plugin.json"
  out=$(printf '%s' "$(inp "v$kind")" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=off HOME="$H" bash "$TMP/$kind/hooks/session-start.sh" --cli claude 2>/dev/null) | ctx)
  case "$out" in *"Surface: off. Plugin version: 1.2.3."*) ok "$kind tree reads .$kind-plugin/plugin.json" ;; *) bad "$kind version: $out" ;; esac
done
out=$(printf '%s' "$(inp p4)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=local HOME="$H" bash "$PH/session-start.sh" --cli claude 2>/dev/null) | ctx)
case "$out" in *Surface:*) bad "local line mentions surface: $out" ;; *) ok "local line has no surface text" ;; esac

echo "== fixed per session: compact and --reuse reload the stored value =="
H=$(new_home)
printf '%s' "$(inp c1)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=cloud HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>&1)
out=$(printf '%s' "$(inp c1 compact)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=off CLAUDE_CODE_REMOTE=true HOME="$H" bash "$PH/session-start.sh" --cli claude 2>/dev/null) | ctx)
case "$out" in *"Surface: cloud."*) ok "compact reloads cloud though env says off" ;; *) bad "compact: $out" ;; esac
[ "$(surf_of "$H" c1)" = cloud ] && ok "compact leaves the stored profile alone" || bad "compact rewrote profile: $(surf_of "$H" c1)"
out=$(printf '%s' "$(inp c1)" | (cd "$TMP/proj" && env -u ROLEPOD_SURFACE HOME="$H" bash "$PH/session-start.sh" --cli claude --reuse 2>/dev/null) | ctx)
case "$out" in *"Surface: cloud."*) ok "--reuse reloads cloud" ;; *) bad "--reuse: $out" ;; esac

echo "== legacy 2-line profile reads local =="
H=$(new_home); mkdir -p "$H/.rolepod/session-profiles/claude"
printf 'full\nproject\n' > "$H/.rolepod/session-profiles/claude/old1.mode"
out=$(printf '%s' "$(inp old1 compact)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=cloud HOME="$H" bash "$PH/session-start.sh" --cli claude 2>/dev/null) | ctx)
[ "$out" = "Active Rolepod workflow profile: full (source: project). This profile is fixed for this session; restart or open a new session to apply configuration changes." ] && ok "2-line profile -> full/project/local, no surface text" || bad "legacy: $out"
printf 'full\nproject\nmars\n' > "$H/.rolepod/session-profiles/claude/old2.mode"
out=$(printf '%s' "$(inp old2 compact)" | (cd "$TMP/proj" && HOME="$H" bash "$PH/session-start.sh" --cli claude 2>/dev/null) | ctx)
case "$out" in *Surface:*) bad "invalid 3rd line not local: $out" ;; *) ok "invalid 3rd line reads local" ;; esac

echo "== --format env and stored profile shape =="
H=$(new_home)
env=$(printf '%s' "$(inp e1)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=cloud HOME="$H" bash "$PH/session-start.sh" --cli cursor --format env 2>/dev/null))
case "$env" in *SURFACE*) bad "--format env gained a surface key: $env" ;; *) ok "--format env unchanged" ;; esac
[ "$(wc -l < "$H/.rolepod/session-profiles/cursor/e1.mode" | tr -d ' ')" = 3 ] && ok "profile file has 3 lines" || bad "profile lines"

[ "$fail" -eq 0 ] && echo "surface: all passed" || { echo "surface: $fail failed"; exit 1; }
