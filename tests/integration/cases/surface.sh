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

echo "== cloud core and off: what SessionStart injects =="
H=$(new_home)
RH="$ROOT/plugins/rolepod/hooks"   # the rendered tree carries the built cores
full_c=$(printf '%s' "$(inp k1)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=cloud HOME="$H" bash "$RH/session-start.sh" --cli claude 2>/dev/null) | full)
case "$full_c" in *"# rolepod — cloud session"*"the host wins"*) ok "cloud: the cloud core is injected" ;; *) bad "cloud core missing" ;; esac
case "$full_c" in *"# rolepod — always-on judgment"*) bad "cloud also injected the full core" ;; *) ok "cloud: no full core" ;; esac
full_o=$(printf '%s' "$(inp k2)" | (cd "$TMP/proj" && env ROLEPOD_SURFACE=off HOME="$H" bash "$RH/session-start.sh" --cli claude 2>/dev/null) | full)
full_l=$(printf '%s' "$(inp k3)" | (cd "$TMP/proj" && env -u CLAUDE_CODE_REMOTE -u ROLEPOD_SURFACE HOME="$H" bash "$RH/session-start.sh" --cli claude 2>/dev/null) | full)
case "$full_l" in *"# rolepod — always-on judgment"*) ok "local: the full core" ;; *) bad "local full core missing" ;; esac
case "$full_o" in *"# rolepod — "*) bad "off injected a core" ;; *) ok "off: no core" ;; esac
python3 -I -c 'import json,sys; m=[h["matcher"] for h in json.load(open(sys.argv[1]))["hooks"]["SessionStart"]]; assert "fork" in m[0].split("|"), m' "$ROOT/adapters/claude/hooks.json" \
  && ok "hooks.json SessionStart matcher includes fork" || bad "fork matcher missing"

echo "== reminders by surface: claim-verify-nudge, gate-reminder =="
R="$TMP/repo"; mkdir -p "$R"; git -C "$R" init -q; mkdir -p "$R/.rolepod/evidence"
nudge() { # <surface> <prompt json string>; profile carries the surface
  local h sid=n$RANDOM; h=$(new_home); mkdir -p "$h/.rolepod/session-profiles/claude"
  printf 'lite\nglobal\n%s\n' "$1" > "$h/.rolepod/session-profiles/claude/$sid.mode"
  printf '{"session_id":"%s","prompt":%s}' "$sid" "$2" | (cd "$R" && env -u ROLEPOD_SESSION_MODE -u ROLEPOD_SESSION_SURFACE CLAUDE_PLUGIN_ROOT="$ROOT" HOME="$h" bash "$HOOKS/claim-verify-nudge.sh" 2>/dev/null) || true
}
out=$(nudge local '"add a logout button"'); case "$out" in *"commission with no tier"*) ok "local: commission gets the route nudge" ;; *) bad "local route nudge missing: ${out:0:80}" ;; esac
out=$(nudge cloud '"add a logout button"'); case "$out" in *"commission with no tier"*) ok "cloud: a person's commission still gets the route nudge" ;; *) bad "cloud route nudge missing: ${out:0:80}" ;; esac
out=$(nudge cloud '"<wake reason=\"spawn\">add a logout button</wake>"'); case "$out" in *"commission with no tier"*) bad "cloud: route nudge fired on a host envelope" ;; *) ok "cloud: a host envelope (<wake ...>) gets no route nudge" ;; esac
out=$(nudge local '"<wake reason=\"spawn\">add a logout button</wake>"'); case "$out" in *"commission with no tier"*) ok "local: the same envelope still nudges (local unchanged)" ;; *) bad "local envelope lost its nudge: ${out:0:80}" ;; esac
out=$(nudge cloud '"<div> fix the header"'); case "$out" in *"commission with no tier"*) ok "cloud: a person's prompt that opens with <div> still gets the route nudge" ;; *) bad "cloud <div> prompt lost its nudge: ${out:0:80}" ;; esac
out=$(nudge cloud '"\n<task-notification>\n<status>done</status>\n</task-notification>\n"'); case "$out" in *"commission with no tier"*) bad "cloud: route nudge on a newline-led envelope" ;; *) ok "cloud: an envelope after an escaped newline gets no route nudge" ;; esac
out=$(nudge cloud '"<wake>add a logout button</wake>"'); case "$out" in *"commission with no tier"*) bad "cloud: route nudge on a \\u003c envelope" ;; *) ok "cloud: a \\u003c-escaped envelope gets no route nudge" ;; esac
out=$(nudge off '"add a logout button"'); [ -z "$out" ] && ok "off: claim-verify-nudge silent" || bad "off nudge: ${out:0:80}"
# context-check note: a transcript whose last turn carried 450k tokens
printf '{"type":"assistant","message":{"usage":{"input_tokens":1000,"cache_read_input_tokens":449000,"cache_creation_input_tokens":0,"output_tokens":10}}}\n' > "$TMP/big.jsonl"
ctxn() { local h sid=c$RANDOM; h=$(new_home); mkdir -p "$h/.rolepod/session-profiles/claude"; printf 'lite\nglobal\n%s\n' "$1" > "$h/.rolepod/session-profiles/claude/$sid.mode"
  printf '{"session_id":"%s","transcript_path":"%s"}' "$sid" "$TMP/big.jsonl" | (cd "$R" && env -u ROLEPOD_SESSION_MODE -u ROLEPOD_SESSION_SURFACE CLAUDE_PLUGIN_ROOT="$ROOT" HOME="$h" bash "$HOOKS/claim-verify-nudge.sh" 2>/dev/null) || true; }
out=$(ctxn local); case "$out" in *context-check*) ok "local: 450k context → context-check note" ;; *) bad "local context-check missing: ${out:0:80}" ;; esac
out=$(ctxn cloud); case "$out" in *context-check*) bad "cloud: context-check note fired" ;; *) ok "cloud: no context-check note" ;; esac
# gate-reminder: a live cross-family job whose diff touches the edited file → the
# REVIEW IN FLIGHT line on local; nothing on off.
GRR="$TMP/grrepo"; mkdir -p "$GRR/src"; git -C "$GRR" init -q; printf 'a\n' > "$GRR/src/a.py"
git -C "$GRR" add -A && git -C "$GRR" -c user.email=t@t -c user.name=t commit -q -m init; printf 'b\n' >> "$GRR/src/a.py"
mkdir -p "$GRR/.rolepod/evidence/external/jobs/j1"
bash -c 'exec -a cross-family-fake sleep 30' & GRJ=$!
echo "$GRJ" > "$GRR/.rolepod/evidence/external/jobs/j1/pid"; date +%s > "$GRR/.rolepod/evidence/external/jobs/j1/started"
gr() { local h sid=g$RANDOM; h=$(new_home); mkdir -p "$h/.rolepod/session-profiles/claude"; printf 'full\nglobal\n%s\n' "$1" > "$h/.rolepod/session-profiles/claude/$sid.mode"
  printf '{"session_id":"%s","tool_name":"Edit","tool_input":{"file_path":"%s/src/a.py"}}' "$sid" "$GRR" | (cd "$GRR" && env -u ROLEPOD_SESSION_MODE -u ROLEPOD_SESSION_SURFACE CLAUDE_PLUGIN_ROOT="$ROOT" HOME="$h" bash "$HOOKS/gate-reminder.sh" 2>/dev/null) || true; }
out=$(gr local); case "$out" in *"REVIEW IN FLIGHT"*) ok "local: gate-reminder speaks on an edit under a live review" ;; *) bad "local gate-reminder silent: ${out:0:80}" ;; esac
out=$(gr cloud); case "$out" in *"REVIEW IN FLIGHT"*) ok "cloud: gate-reminder still speaks" ;; *) bad "cloud gate-reminder silent: ${out:0:80}" ;; esac
out=$(gr off); [ -z "$out" ] && ok "off: gate-reminder silent on the same edit" || bad "off gate-reminder spoke: ${out:0:80}"
kill "$GRJ" 2>/dev/null; wait "$GRJ" 2>/dev/null || true

echo "== cloud session started outside a repo: mode pending until a hook runs in one =="
H=$(new_home); mkdir -p "$H/.rolepod"; printf '{"workflow":{"mode":"lite"}}' > "$H/.rolepod/config.json"
OUT_DIR="$TMP/outside"; mkdir -p "$OUT_DIR"
CR="$TMP/clone"; mkdir -p "$CR/.rolepod" "$CR/sub"; git -C "$CR" init -q; printf '{"workflow":{"mode":"full"}}' > "$CR/.rolepod/config.json"
printf '{"cwd":"%s","session_id":"pd1","source":"startup"}' "$OUT_DIR" | (cd "$OUT_DIR" && env -u ROLEPOD_PROJECT_ROOT CLAUDE_CODE_REMOTE=true HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>&1)
pf="$H/.rolepod/session-profiles/claude/pd1.mode"
[ "$(sed -n 4p "$pf")" = pending ] && [ "$(sed -n 1p "$pf")" = lite ] && ok "outside a repo on cloud: lite (global) stored with a pending marker" || bad "pending profile: $(tr '\n' ' ' < "$pf")"
( . "$HOOKS/lib/session-mode.sh"; unset ROLEPOD_SESSION_MODE ROLEPOD_SESSION_SURFACE; cd "$OUT_DIR"; HOME="$H" rolepod_session_profile_load '{"session_id":"pd1","cwd":"'"$OUT_DIR"'"}' claude; echo "$ROLEPOD_SESSION_MODE" ) > "$TMP/pd.out"
[ "$(cat "$TMP/pd.out")" = lite ] && [ "$(sed -n 4p "$pf")" = pending ] && ok "a hook still outside any repo keeps lite and the marker" || bad "outside load: $(cat "$TMP/pd.out") / $(tr '\n' ' ' < "$pf")"
( . "$HOOKS/lib/session-mode.sh"; unset ROLEPOD_SESSION_MODE ROLEPOD_SESSION_SURFACE; HOME="$H" CLAUDE_CODE_REMOTE=true rolepod_session_profile_load '{"session_id":"pd1","cwd":"'"$CR/sub"'"}' claude; echo "$ROLEPOD_SESSION_MODE $ROLEPOD_SESSION_SOURCE $ROLEPOD_SESSION_SURFACE" ) > "$TMP/pd.out"
[ "$(cat "$TMP/pd.out")" = "full project cloud" ] && [ "$(wc -l < "$pf" | tr -d ' ')" = 3 ] && ok "the first hook inside the clone reads its config once: full/project, marker gone" || bad "upgrade: $(cat "$TMP/pd.out") / $(tr '\n' ' ' < "$pf")"
printf '{"workflow":{"mode":"standard"}}' > "$CR/.rolepod/config.json"
( . "$HOOKS/lib/session-mode.sh"; unset ROLEPOD_SESSION_MODE ROLEPOD_SESSION_SURFACE; HOME="$H" rolepod_session_profile_load '{"session_id":"pd1","cwd":"'"$CR"'"}' claude; echo "$ROLEPOD_SESSION_MODE" ) > "$TMP/pd.out"
[ "$(cat "$TMP/pd.out")" = full ] && ok "after the upgrade the mode is fixed again (a config edit does not change it)" || bad "re-read after upgrade: $(cat "$TMP/pd.out")"
H=$(new_home); mkdir -p "$H/.rolepod"; printf '{"workflow":{"mode":"lite"}}' > "$H/.rolepod/config.json"
printf '{"cwd":"%s","session_id":"pd2","source":"startup"}' "$OUT_DIR" | (cd "$OUT_DIR" && env -u CLAUDE_CODE_REMOTE -u ROLEPOD_PROJECT_ROOT HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>&1)
[ "$(wc -l < "$H/.rolepod/session-profiles/claude/pd2.mode" | tr -d ' ')" = 3 ] && ok "local outside a repo: no pending marker (local unchanged)" || bad "local got a marker"
printf '{"workflow":{"mode":"full"}}' > "$CR/.rolepod/config.json"
printf '{"cwd":"%s","session_id":"pd3","source":"startup"}' "$OUT_DIR" | (cd "$OUT_DIR" && env CLAUDE_CODE_REMOTE=true ROLEPOD_PROJECT_ROOT="$CR" HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>&1)
pf="$H/.rolepod/session-profiles/claude/pd3.mode"
[ "$(sed -n 1p "$pf")$(sed -n 2p "$pf")" = fullproject ] && [ "$(wc -l < "$pf" | tr -d ' ')" = 3 ] && ok "started outside a repo with ROLEPOD_PROJECT_ROOT set → that repo's mode, no marker" || bad "ROLEPOD_PROJECT_ROOT: $(tr '\n' ' ' < "$pf")"

printf '{"surface":"local"}' > "$CR/.rolepod/config.json"
printf '{"cwd":"%s","session_id":"pd4","source":"startup"}' "$OUT_DIR" | (cd "$OUT_DIR" && env -u ROLEPOD_PROJECT_ROOT CLAUDE_CODE_REMOTE=true HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>&1)
pf="$H/.rolepod/session-profiles/claude/pd4.mode"
( . "$HOOKS/lib/session-mode.sh"; unset ROLEPOD_SESSION_MODE ROLEPOD_SESSION_SURFACE; HOME="$H" CLAUDE_CODE_REMOTE=true rolepod_session_profile_load '{"session_id":"pd4","cwd":"'"$CR"'"}' claude; echo "$ROLEPOD_SESSION_SURFACE" ) > "$TMP/pd.out"
[ "$(cat "$TMP/pd.out")" = local ] && [ "$(sed -n 3p "$pf")" = local ] && [ "$(wc -l < "$pf" | tr -d ' ')" = 3 ] && ok "pending upgrade reads the repo's surface: local, stored, marker gone" || bad "pending surface: $(cat "$TMP/pd.out") / $(tr '\n' ' ' < "$pf")"
printf '{"workflow":{"mode":"full"}}' > "$CR/.rolepod/config.json"
H=$(new_home)
printf '{"cwd":"%s","session_id":"pd5","source":"startup"}' "$OUT_DIR" | (cd "$OUT_DIR" && env -u CLAUDE_CODE_REMOTE -u ROLEPOD_SURFACE ROLEPOD_PROJECT_ROOT="$CR" HOME="$H" bash "$PH/session-start.sh" --cli claude >/dev/null 2>&1)
pf="$H/.rolepod/session-profiles/claude/pd5.mode"
[ "$(sed -n 2p "$pf")" != project ] && ok "local outside a repo ignores a preset ROLEPOD_PROJECT_ROOT (local unchanged)" || bad "local used the preset root: $(tr '\n' ' ' < "$pf")"
WM="$ROOT/core/skills/using-rolepod/scripts/workflow-mode.sh"
H=$(new_home)
out=$(cd "$OUT_DIR" && env -u ROLEPOD_SESSION_MODE -u ROLEPOD_SESSION_SURFACE ROLEPOD_SESSION_CLI=claude ROLEPOD_SESSION_ID=nope CLAUDE_CODE_REMOTE=true HOME="$H" bash "$WM" --surface 2>/dev/null)
[ "$out" = cloud ] && ok "workflow-mode --surface with a CLI but no profile resolves (cloud), not a placeholder local" || bad "--surface no profile: $out"

[ "$fail" -eq 0 ] && echo "surface: all passed" || { echo "surface: $fail failed"; exit 1; }
