#!/bin/bash
# skills-only install — the rendered skills/ tree alone (no hooks/ folder anywhere)
# runs plan-lint, ticket, cross-family and workflow-mode; a tree missing a bundled
# helper stops with a message naming the fallback, never a traceback or a silent
# wrong result. SKILLS_SRC overrides the tree under test (red proof: a pre-change copy).
# Hermetic: it re-runs itself under `env -i` (no CLI session variables), with an isolated
# HOME holding a fixture config (a non-default mode, the pool on) and a stub pool member.
set -uo pipefail
unset ROLEPOD_REVIEW_AT   # an ambient value must not leak in; a case sets it with a prefix

if [ -z "${SKILLS_ONLY_ISOLATED:-}" ]; then
  exec env -i PATH="$PATH" TMPDIR="${TMPDIR:-/tmp}" SKILLS_SRC="${SKILLS_SRC:-}" SKILLS_ONLY_ISOLATED=1 bash "${BASH_SOURCE[0]}"
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SRC="${SKILLS_SRC:-$ROOT/skills}"
fail=0
TMP=$(mktemp -d)
[ -n "$TMP" ] && [ -d "$TMP" ] || { echo "skills-only: mktemp -d failed" >&2; exit 1; }
trap 'rm -rf "$TMP"' EXIT

ok()  { echo "  ✓ $1"; }
bad() { echo "  ✗ $1"; fail=$((fail+1)); }
has() { printf '%s' "$1" | grep -qE -- "$2"; }   # has <text> <ERE>

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

# Isolated HOME: the fixture config is the only config; a stub `codex` is the only pool member.
export HOME="$TMP/home"
mkdir -p "$HOME/.rolepod" "$TMP/bin"
printf '%s\n' '{"workflow":{"mode":"standard"},"pool":{"cross-family":"on","reviewer":{"review":"codex"}}}' > "$HOME/.rolepod/config.json"
printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/codex"; chmod +x "$TMP/bin/codex"
export PATH="$TMP/bin:$PATH"
LEAD=(--lead claude)

mkproj() { # $1 = dir — a repo holding one valid per-task-worktree plan
  mkdir -p "$1" && cd "$1" || exit 1
  git init -q . && git symbolic-ref HEAD refs/heads/main
  cat > plan.md <<'EOF'
# Sample Feature Plan

## Tasks

### Task 1: build the widget
- **Delivers:** the widget exists.
- **Blocked by:** none
- [ ] **Files:** `widget.txt`
- [ ] **Change:** create widget.txt
- [ ] **Test / evidence:** cat widget.txt
- [ ] **Command:** `true`
- **Owner:** backend-developer
- **Done when:** true

## Parallel layout
A per-task worktree fixture: the first line is not "Sequential".
Sequential — single owner.

## Failure policy
Default: stop after 2 failed attempts (never a 4th).
EOF
  git add -A && git update-ref refs/heads/main "$(git commit-tree "$(git write-tree)" -m init)" && git reset -q
}

# The tree under test sits alone: no hooks/ above it, none beside it.
mkdir -p "$TMP/only"
cp -R "$SRC" "$TMP/only/skills"
[ ! -e "$TMP/only/hooks" ] && [ -z "$(find "$TMP/only" -type d -name hooks)" ] \
  && ok "fixture holds no hooks/ folder" || bad "fixture holds a hooks/ folder"
S="$TMP/only/skills"

# ── full skills tree: every script works, and reads the fixture config ───
P="$TMP/p1"; mkproj "$P"
out=$(bash "$S/write-plan/scripts/plan-lint.sh" plan.md 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && has "$out" 'plan-lint: PASS'; } && ok "plan-lint PASS on a valid plan" || bad "plan-lint on a valid plan: rc=$rc [$out]"
out=$(bash "$S/write-plan/scripts/plan-lint.sh" --brief 1 plan.md 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && has "$out" '^Workflow mode: standard' && ! has "$out" 'is missing|Traceback|No such file'; } && ok "plan-lint --brief reads the fixture mode (standard)" || bad "plan-lint --brief: rc=$rc [$out]"
out=$(ROLEPOD_REVIEW_AT=pr bash "$S/write-plan/scripts/plan-lint.sh" --review-set --tier R3 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && has "$out" 'the review is on the pull request' && ! has "$out" 'lens: spec|is missing'; } && ok "plan-lint --review-set reads ROLEPOD_REVIEW_AT through the bundled reader (pr cell)" || bad "plan-lint --review-set pr: rc=$rc [$out]"
out=$(bash "$S/using-rolepod/scripts/workflow-mode.sh" --source 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && has "$out" '^standard \(' && ! has "$out" 'is missing'; } && ok "workflow-mode reads the fixture mode (standard)" || bad "workflow-mode: rc=$rc [$out]"
out=$(bash "$S/cross-family/scripts/cross-family.sh" "${LEAD[@]}" --pool-names 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && has "$out" '^codex$' && ! has "$out" 'is missing'; } && ok "cross-family --pool-names reads the bundled reader" || bad "cross-family --pool-names: rc=$rc [$out]"
out=$(bash "$S/implement-plan/scripts/ticket.sh" start plan.md 1 2>&1); rc=$?
hf=$(printf '%s\n' "$out" | sed -n '1p' | awk '{print $1}')
wt=$(printf '%s\n' "$out" | sed -n '1p' | awk '{print $2}')
{ [ "$rc" -eq 0 ] && [ -d "$wt" ] && ! has "$out" 'is missing'; } && ok "ticket start builds the task worktree" || bad "ticket start: rc=$rc [$out]"
mkdir -p "$wt/docs/rolepod/notes"; echo seed > "$wt/docs/rolepod/notes/seed.md"
out=$(bash "$S/implement-plan/scripts/ticket.sh" finish "$wt" 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && ! has "$out" 'is missing' && [ -f "$P/docs/rolepod/notes/seed.md" ] && [ ! -d "$wt" ]; } && ok "ticket finish rescues docs/rolepod into the base through the bundled docs-mode" || bad "ticket finish: rc=$rc [$out]"

# ── a bundled helper missing: a message naming the fallback ──────────────
D="$TMP/strip"; mkdir -p "$D"; cp -R "$SRC" "$D/skills"
find "$D" \( -name rolepod_config.py -o -name session-mode.sh -o -name docs-mode.sh \) -delete
P="$TMP/p2"; mkproj "$P"
out=$(bash "$D/skills/write-plan/scripts/plan-lint.sh" --brief 1 plan.md 2>&1); rc=$?
n=$(printf '%s\n' "$out" | grep -c 'rolepod_config.py is missing')
{ [ "$rc" -eq 0 ] && [ "$n" -eq 1 ] && has "$out" 'session-mode.sh is missing' && has "$out" '^Workflow mode: lite'; } && ok "plan-lint without its helpers names both, once each, and falls back to lite" || bad "plan-lint stripped: rc=$rc [$out]"
out=$(bash "$D/skills/write-plan/scripts/plan-lint.sh" --review-set --tier R2 --mode standard 2>&1); rc=$?
n=$(printf '%s\n' "$out" | grep -c 'rolepod_config.py is missing')
{ [ "$rc" -eq 0 ] && [ "$n" -eq 1 ] && has "$out" '^Review: '; } && ok "plan-lint --review-set --mode without its reader says so once" || bad "plan-lint --review-set stripped: rc=$rc [$out]"
out=$(ROLEPOD_REVIEW_AT=pr bash "$D/skills/write-plan/scripts/plan-lint.sh" --review-set --tier R3 --mode lite 2>&1); rc=$?
n=$(printf '%s\n' "$out" | grep -c 'rolepod_config.py is missing')
{ [ "$rc" -eq 0 ] && [ "$n" -eq 1 ] && has "$out" 'lens: spec' && ! has "$out" 'on the pull request'; } && ok "plan-lint --review-set with no reader reads the env as local (the lens cell), one notice" || bad "plan-lint stripped, env pr: rc=$rc [$out]"
out=$(bash "$D/skills/write-plan/scripts/plan-lint.sh" --review-set --tier R3 --mode lite --review-at pr 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && has "$out" 'on the pull request' && ! has "$out" 'is missing'; } && ok "plan-lint --review-set --review-at pr needs no reader" || bad "plan-lint stripped, flag pr: rc=$rc [$out]"
out=$(ROLEPOD_SESSION_MODE=standard ROLEPOD_SESSION_SOURCE=global bash "$D/skills/write-plan/scripts/plan-lint.sh" --brief 1 plan.md 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && has "$out" 'rolepod_config.py is missing' && has "$out" '^Workflow mode: standard'; } && ok "plan-lint with a session mode in the env still says its reader is missing" || bad "plan-lint stripped, env mode: rc=$rc [$out]"
out=$(bash "$D/skills/using-rolepod/scripts/workflow-mode.sh" 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && has "$out" 'rolepod_config.py is missing' && has "$out" 'session-mode.sh is missing' && has "$out" '^lite$'; } && ok "workflow-mode without its helpers says so and prints lite" || bad "workflow-mode stripped: rc=$rc [$out]"
out=$(bash "$D/skills/cross-family/scripts/cross-family.sh" "${LEAD[@]}" --pool-names 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && has "$out" 'pool reader is missing'; } && ok "cross-family without its reader says the pool is off" || bad "cross-family stripped: rc=$rc [$out]"
out=$(bash "$D/skills/implement-plan/scripts/ticket.sh" start plan.md 1 2>&1); rc=$?
hl=$(printf '%s\n' "$out" | grep -m1 '/handoffs/')   # the notices come first on stderr; the handoff line follows
hf=$(printf '%s\n' "$hl" | awk '{print $1}')
wt=$(printf '%s\n' "$hl" | awk '{print $2}')
{ [ "$rc" -eq 0 ] && [ -d "$wt" ] && has "$out" 'rolepod_config.py is missing'; } && ok "ticket start with a stripped reader still builds the worktree and passes the notice on" || bad "ticket start stripped: rc=$rc [$out]"
{ [ -f "$hf" ] && [ "$(sed -n '1p' "$hf")" = "# Task 1: build the widget" ] && ! grep -q 'is missing' "$hf"; } && ok "the handoff keeps the brief on line 1, no notice in it" || bad "handoff line 1: [$(sed -n '1p' "$hf" 2>/dev/null)]"
rcpt=$(find "$P/docs/rolepod/tasks" -name 'task-01.md' | head -1)
{ [ -n "$rcpt" ] && [ "$(sed -n '1p' "$rcpt")" = "# Task 1 — build the widget" ]; } && ok "the receipt title is intact" || bad "receipt title: [$(sed -n '1p' "$rcpt" 2>/dev/null)]"
out=$(bash "$D/skills/implement-plan/scripts/ticket.sh" finish "$wt" 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && has "$out" 'docs-mode.sh is missing'; } && ok "ticket finish without docs-mode says the rescue is skipped" || bad "ticket finish stripped: rc=$rc [$out]"

# ── a skill folder missing: the script names it ──────────────────────────
D2="$TMP/nolint"; mkdir -p "$D2"; cp -R "$SRC" "$D2/skills"; rm -rf "$D2/skills/write-plan"
P="$TMP/p3"; mkproj "$P"
out=$(bash "$D2/skills/implement-plan/scripts/ticket.sh" start plan.md 1 2>&1); rc=$?
{ [ "$rc" -ne 0 ] && has "$out" 'plan-lint.sh not found'; } && ok "ticket start without write-plan stops naming it" || bad "ticket without write-plan: rc=$rc [$out]"
D3="$TMP/noadv"; mkdir -p "$D3"; cp -R "$SRC" "$D3/skills"; rm -rf "$D3/skills/adversarial-review"
printf 'brief\n' > "$TMP/brief.md"
out=$(bash "$D3/skills/cross-family/scripts/cross-family.sh" "${LEAD[@]}" --kind review --adversarial --brief "$TMP/brief.md" 2>&1); rc=$?
{ [ "$rc" -eq 2 ] && has "$out" 'needs the adversarial-review skill' && ! has "$out" 'Traceback|No such file'; } && ok "cross-family --adversarial without the stance skill stops naming it" || bad "cross-family without adversarial-review: rc=$rc [$out]"

if [ "$fail" -eq 0 ]; then echo "  ✓ pass"; exit 0; else echo "  ✗ fail ($fail)"; exit 1; fi
