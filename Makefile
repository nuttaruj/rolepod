# Rolepod release gate. One command per test phase.
#
# Usage:
#   make test-static       — fast (<5s) — syntax + JSON/TOML parse + render-clean + lean-surface
#   make test-integration  — slow local tests (skips per-case if deps missing)
#   make test              — test-static (release gate)
#   make test-all          — test-static + test-integration
#
# Rolepod does NOT ship `claude -p` headless behavior tests. The framework
# targets interactive Claude Code sessions (Define → Plan → Build → Review →
# Ship), which `-p` single-turn mode does not exercise. Each
# static/ file runs the real hook or script at its own seam; tests/lint/
# holds the file-shape checks (lean-surface covers the structural invariants
# a seam test can't: skill count, tier agreement, rendered-bundle shape).
#
# Each command exits 0 on pass/skip and non-zero only on hard fail.

# Tests run as on a local machine: a cloud host (CLAUDE_CODE_REMOTE=true) or a
# forced surface would switch SessionStart to the cloud core. Surface cases set them per call.
unexport CLAUDE_CODE_REMOTE ROLEPOD_SURFACE ROLEPOD_SESSION_SURFACE

.PHONY: test test-static lint test-integration test-all render install doctor help version-bump

help:
	@echo "Rolepod test commands:"
	@echo "  make test-static                  — bash syntax + JSON/TOML parse + render-clean + lean-surface"
	@echo "  make lint                         — file-shape checks in tests/lint/ (part of test-static)"
	@echo "  make test-integration             — structural integration fixtures (slow, local)"
	@echo "  make test                         — test-static (release gate)"
	@echo "  make test-all                     — test-static + test-integration"
	@echo "  make doctor                       — live self-test: hooks fire + deny paths prove out + per-CLI tier"
	@echo "  make stats                        — read phase-log/bypass evidence: tier distribution, verdicts, bypasses"
	@echo "  make bench-hooks                  — wall-time of every Claude hook on a synthetic transcript (advisory; RUNS=5 SIZE_MB=8)"
	@echo "  make contract-check               — installed CLI binaries vs tests/contract/*.snapshot (hook events, tool names, model ids, effort enum)"
	@echo "  make contract-update              — rewrite the snapshots from the installed binaries after reviewing a DRIFT"
	@echo ""
	@echo "  make render                       — render adapters to build/rendered/"
	@echo "  make version-bump VERSION=2.x.y   — bump 6 source manifests + re-render the 4 derived copies"
	@echo "  make install                      — install --target=claude --force into ~/.claude/"

test-static:
	@echo "── test-static ──"
	@bash -n install.sh && echo "  ✓ install.sh syntax"
	@bash -n bootstrap.sh && echo "  ✓ bootstrap.sh syntax"
	@bash -n build/render.sh && echo "  ✓ render.sh syntax"
	@for f in hooks/*.sh; do bash -n "$$f" || { echo "  ✗ $$f"; exit 1; }; done
	@echo "  ✓ hooks/*.sh syntax"
	@for f in adapters/codex/plugins/rolepod/hooks/*.sh; do bash -n "$$f" || { echo "  ✗ $$f"; exit 1; }; done
	@echo "  ✓ codex hooks/*.sh syntax"
	@for f in adapters/cursor/scripts/*.sh; do bash -n "$$f" || { echo "  ✗ $$f"; exit 1; }; done
	@echo "  ✓ cursor scripts/*.sh syntax"
	@python3 -c "import ast; ast.parse(open('hooks/lib/session_state.py').read())" && echo "  ✓ hooks/lib/session_state.py syntax"
	@python3 -m json.tool adapters/codex/plugins/rolepod/.codex-plugin/plugin.json >/dev/null && echo "  ✓ codex plugin.json"
	@python3 -m json.tool adapters/codex/plugins/rolepod/hooks/hooks.json >/dev/null && echo "  ✓ codex hooks.json"
	@python3 -m json.tool adapters/claude/.claude-plugin/plugin.json >/dev/null && echo "  ✓ claude plugin.json"
	@python3 -m json.tool adapters/claude/.claude-plugin/marketplace.json >/dev/null && echo "  ✓ claude marketplace.json"
	@python3 -m json.tool adapters/claude/hooks.json >/dev/null && echo "  ✓ claude hooks.json"
	@! grep -rlE '^[a-z_]+: [^"'"'"'{[].*: ' plugins/rolepod/agents/ plugins/rolepod-cursor/agents/ adapters/*/agent-frontmatter/ | grep . && echo "  ✓ committed agent frontmatters carry no unquoted colon scalars (packaging validation)"
	@python3 -m json.tool adapters/cursor/.cursor-plugin/plugin.json >/dev/null && echo "  ✓ cursor plugin.json"
	@python3 -m json.tool adapters/cursor/.cursor-plugin/marketplace.json >/dev/null && echo "  ✓ cursor marketplace.json"
	@python3 -m json.tool adapters/cursor/hooks/hooks.json >/dev/null && echo "  ✓ cursor hooks.json"
	@$(MAKE) -s test-render-clean
	@$(MAKE) -s lint
	@bash tests/static/hook-agent-matching.sh
	@bash tests/static/subagent-write-scope.sh
	@bash tests/static/precommit-gate-lead-cli.sh
	@bash tests/static/selfdo-nudge.sh
	@bash tests/static/backup-retention.sh
	@bash tests/static/always-on-hook.sh
	@bash tests/static/push-ref-check.sh
	@bash tests/static/cursor-host-guard.sh
	@bash tests/static/path-verdicts.sh
	@bash tests/static/route-record-formats.sh
	@bash tests/static/load-lock.sh
	@echo "  → static checks passed"

# lint — file-shape checks (tests/lint/*.sh): skill-tree parity, lean-surface
# invariants, type-name sets, English-only, agent turn cap, hook message size.
lint:
	@bash tests/lint/skill-tree-parity.sh
	@$(MAKE) -s test-lean-surface
	@bash tests/lint/type-name-sets.sh
	@bash tests/lint/hook-message-lean.sh
	@bash tests/lint/english-only.sh
	@bash tests/lint/agent-turn-cap.sh

# lean-surface — anti-drift guards that lock in structural invariants:
#   - filesystem skill dirs = 19 (the 18 phase/helper skills + rolepod-stats)
#   - deepen-codebase / write-prototype disable-model-invocation shape
#   - no SKILL.md prose line past 600 chars
#   - all 18 skills carry frontmatter name + description
#   - plugins/ ships only allow-listed extensions, no secret-shaped files
#   - version manifests: 10 carriers on one 2.x/0.x lockstep pair
#   - evidence JSONL examples in skills parse as JSON
#   - every agent overlay carries a valid tier; Claude/Codex/agy agree
#   - 4 generated Codex agent TOMLs parse valid
#   - no competitor brand refs in source / entry docs
#   - every agent's skills: preload names an existing model-invocable skill directory, and each CLI renders it by its PRELOAD_MODE
#   - codex bundles AGENTS.rolepod.md, never a file named AGENTS.md
#   - no Codex agent overlay pins effort above xhigh
# Wired into test-static so every release gate sees it.
test-lean-surface:
	@bash tests/lint/lean-surface.sh

# render-clean — run the renderer, then:
#   (a) assert the committed marketplace trees match the generator output.
#   (b) assert build/rendered/ produced expected entry docs.
#   (c) assert no `{{INCLUDE: ...}}` placeholders leaked into rendered
#       output (template directive wasn't resolved).
#
# build/rendered/ itself is gitignored (per build/rendered/.gitignore) so
# we don't git-diff it; we instead check structural invariants directly.
test-render-clean:
	@bash build/render.sh --target=all >/dev/null
	@if ! git diff --quiet -- skills/ .claude-plugin/ plugins/rolepod/ .agents/ plugins/rolepod-codex/ .cursor-plugin/ plugins/rolepod-cursor/ 2>/dev/null; then \
		echo "  ✗ render-clean: committed marketplace tree drifted from build/render.sh output."; \
		echo "    Run: make render && git add skills/ .claude-plugin/ plugins/rolepod/ .agents/ plugins/rolepod-codex/ .cursor-plugin/ plugins/rolepod-cursor/ && commit."; \
		git diff --stat -- skills/ .claude-plugin/ plugins/rolepod/ .agents/ plugins/rolepod-codex/ .cursor-plugin/ plugins/rolepod-cursor/; \
		exit 1; \
	fi
	@for f in build/rendered/codex/AGENTS.md build/rendered/antigravity/AGENTS.md; do \
		[ -f "$$f" ] || { echo "  ✗ render-clean: expected output missing: $$f"; exit 1; }; \
	done
	@[ -f .claude-plugin/marketplace.json ] && [ -f plugins/rolepod/.claude-plugin/plugin.json ] || { echo "  ✗ render-clean: committed Claude marketplace tree missing"; exit 1; }
	@[ -f .agents/plugins/marketplace.json ] && [ -f plugins/rolepod-codex/.codex-plugin/plugin.json ] || { echo "  ✗ render-clean: committed Codex marketplace tree missing"; exit 1; }
	@[ -f .cursor-plugin/marketplace.json ] && [ -f plugins/rolepod-cursor/.cursor-plugin/plugin.json ] || { echo "  ✗ render-clean: committed Cursor marketplace tree missing"; exit 1; }
	@[ -f plugins/rolepod-cursor/rules/always-on-core.mdc ] || { echo "  ✗ render-clean: cursor always-on-core.mdc missing"; exit 1; }
	@[ ! -f plugins/rolepod/CLAUDE.md ] || { echo "  ✗ render-clean: Claude ships no entry doc — plugins/rolepod/CLAUDE.md should not exist"; exit 1; }
	@leak_files=$$(grep -rl '{{INCLUDE:' build/rendered/ skills/ plugins/rolepod/ plugins/rolepod-codex/ plugins/rolepod-cursor/ 2>/dev/null || true); \
	if [ -n "$$leak_files" ]; then \
		echo "  ✗ render-clean: unresolved {{INCLUDE: ...}} placeholders in:"; \
		echo "$$leak_files" | sed 's/^/      /'; \
		exit 1; \
	fi
	@echo "  ✓ render-clean: committed marketplace trees match generator output"
	@echo "  ✓ render-clean: codex AGENTS.md + antigravity AGENTS.md present, no {{INCLUDE}} leak"

test-integration:
	@echo "── test-integration ──"
	@bash tests/integration/run.sh

# Default `make test` = static gate. Static covers render-clean + lean-surface
# structural invariants + syntax + JSON/TOML parse + the per-hook behavioral
# static/ files. Rolepod does not ship `claude -p` headless behavior tests —
# the framework targets interactive Claude Code sessions, which `-p`
# single-turn mode does not exercise.
test: test-static

# Full local sweep — static + integration structural fixtures.
test-all: test-static test-integration

render:
	@bash build/render.sh --target=all

# Version bump — seds the 6 source manifests, re-renders the 4 committed
# derived copies. lean-surface pins all 10 carriers to one 2.x/0.x pair.
version-bump:
	@bash scripts/bump-version.sh $(VERSION)

# Live enforcement self-test — proves the deny paths with synthetic fixtures
# and reports installed version + enforcement tier per CLI.
doctor:
	@bash scripts/doctor.sh

# Usage evidence readout — the observational half of "does the ceremony pay
# for itself" (the controlled half is an eval harness).
stats:
	@bash core/skills/rolepod-stats/scripts/stats.sh

# Hook wall-time — the advisory bench (never a gate): median / max per hook
# on a synthetic transcript + throwaway repo, and the sum per tool-call shape.
bench-hooks:
	@bash scripts/bench-hooks.sh

# CLI contract — the facts the hooks and tier pins depend on, read from the
# installed binaries and diffed against the committed snapshot. Exit 1 on
# drift, 2 when a binary or snapshot cannot be observed (never green then).
contract-check:
	@if [ -f scripts/contract-snapshot.sh ]; then bash scripts/contract-snapshot.sh --check; else echo "SKIP: scripts/contract-snapshot.sh absent (gitignored)"; fi
contract-update:
	@if [ -f scripts/contract-snapshot.sh ]; then bash scripts/contract-snapshot.sh --update; else echo "SKIP: scripts/contract-snapshot.sh absent (gitignored)"; fi

install:
	@./install.sh --target=claude --force
