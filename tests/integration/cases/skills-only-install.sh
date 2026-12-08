#!/bin/bash
# skills-only install — the rendered skills/ tree alone (no hooks/ folder anywhere)
# runs plan-lint, ticket, cross-family and workflow-mode; a tree missing a bundled
# helper stops with a message naming the fallback, never a traceback or a silent
# wrong result. SKILLS_SRC overrides the tree under test (red proof: a pre-change copy).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SRC="${SKILLS_SRC:-$ROOT/skills}"
fail=0
TMP=$(mktemp -d)
[ -n "$TMP" ] && [ -d "$TMP" ] || { echo "skills-only: mktemp -d failed" >&2; exit 1; }
trap 'rm -rf "$TMP"' EXIT

ok()  { echo "  ✓ $1"; }
bad() { echo "  ✗ $1"; fail=$((fail+1)); }

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset ROLEPOD_SESSION_MODE ROLEPOD_SESSION_SOURCE ROLEPOD_SESSION_CLI CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID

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

# ── full skills tree: every script works ─────────────────────────────────
P="$TMP/p1"; mkproj "$P"
out=$(bash "$S/write-plan/scripts/plan-lint.sh" plan.md 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'plan-lint: PASS'; } && ok "plan-lint PASS on a valid plan" || bad "plan-lint on a valid plan: rc=$rc [$out]"
out=$(bash "$S/write-plan/scripts/plan-lint.sh" --brief 1 plan.md 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q '^Workflow mode: ' && ! printf '%s' "$out" | grep -qE 'Traceback|No such file'; } && ok "plan-lint --brief resolves the workflow mode" || bad "plan-lint --brief: rc=$rc [$out]"
out=$(bash "$S/using-rolepod/scripts/workflow-mode.sh" --source 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -qE '^(lite|standard|full) \('; } && ok "workflow-mode prints mode (source)" || bad "workflow-mode: rc=$rc [$out]"
out=$(bash "$S/cross-family/scripts/cross-family.sh" --pool-names 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q '^codex$' && ! printf '%s' "$out" | grep -q 'missing'; } && ok "cross-family --pool-names reads the bundled reader" || bad "cross-family --pool-names: rc=$rc [$out]"
out=$(bash "$S/implement-plan/scripts/ticket.sh" start plan.md 1 2>&1); rc=$?
wt=$(printf '%s\n' "$out" | sed -n '1p' | awk '{print $2}')
{ [ "$rc" -eq 0 ] && [ -d "$wt" ]; } && ok "ticket start builds the task worktree" || bad "ticket start: rc=$rc [$out]"
out=$(bash "$S/implement-plan/scripts/ticket.sh" finish "$wt" 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && ! printf '%s' "$out" | grep -q 'docs-mode.sh is missing'; } && ok "ticket finish rescues docs through the bundled docs-mode" || bad "ticket finish: rc=$rc [$out]"

# ── a bundled helper missing: a message naming the fallback ──────────────
D="$TMP/strip"; mkdir -p "$D"; cp -R "$SRC" "$D/skills"
find "$D" \( -name rolepod_config.py -o -name session-mode.sh -o -name docs-mode.sh \) -delete
P="$TMP/p2"; mkproj "$P"
out=$(bash "$D/skills/write-plan/scripts/plan-lint.sh" --brief 1 plan.md 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'rolepod_config.py is missing' && printf '%s' "$out" | grep -q '^Workflow mode: lite'; } && ok "plan-lint without its reader says so and falls back to lite" || bad "plan-lint stripped: rc=$rc [$out]"
out=$(env HOME="$TMP/nohome" bash "$D/skills/using-rolepod/scripts/workflow-mode.sh" 2>&1); rc=$?
{ [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'rolepod_config.py is missing' && printf '%s' "$out" | grep -q '^lite$'; } && ok "workflow-mode without its reader says so and prints lite" || bad "workflow-mode stripped: rc=$rc [$out]"
out=$(bash "$D/skills/cross-family/scripts/cross-family.sh" --pool-names 2>&1); rc=$?
printf '%s' "$out" | grep -q 'pool reader is missing' && ok "cross-family without its reader says the pool is off" || bad "cross-family stripped: rc=$rc [$out]"
out=$(bash "$D/skills/implement-plan/scripts/ticket.sh" start plan.md 1 2>&1); rc=$?
wt=$(printf '%s\n' "$out" | sed -n '1p' | awk '{print $2}')
out=$(bash "$D/skills/implement-plan/scripts/ticket.sh" finish "$wt" 2>&1); rc=$?
printf '%s' "$out" | grep -q 'docs-mode.sh is missing' && ok "ticket finish without docs-mode says the rescue is skipped" || bad "ticket finish stripped: rc=$rc [$out]"

# ── a skill folder missing: the script names it ──────────────────────────
D2="$TMP/nolint"; mkdir -p "$D2"; cp -R "$SRC" "$D2/skills"; rm -rf "$D2/skills/write-plan"
P="$TMP/p3"; mkproj "$P"
out=$(bash "$D2/skills/implement-plan/scripts/ticket.sh" start plan.md 1 2>&1); rc=$?
{ [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q 'plan-lint.sh not found'; } && ok "ticket start without write-plan stops naming it" || bad "ticket without write-plan: rc=$rc [$out]"
D3="$TMP/noadv"; mkdir -p "$D3"; cp -R "$SRC" "$D3/skills"; rm -rf "$D3/skills/adversarial-review"
out=$(bash "$D3/skills/cross-family/scripts/cross-family.sh" --kind review --adversarial --brief /dev/null 2>&1); rc=$?
{ [ "$rc" -ne 0 ] && ! printf '%s' "$out" | grep -qE 'Traceback|No such file'; } && ok "cross-family --adversarial without the stance skill stops cleanly (rc=$rc)" || bad "cross-family without adversarial-review: rc=$rc [$out]"

if [ "$fail" -eq 0 ]; then echo "  ✓ pass"; exit 0; else echo "  ✗ fail ($fail)"; exit 1; fi
