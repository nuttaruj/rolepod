---
name: cross-family
description: Use when a skill names a cross-family kind (review, critique, consult), the user wants another CLI's opinion, or asks to set up or change the pool.
---

# Cross-family — another CLI's opinion, one command

Turns a diff, a spec draft or a stuck bug into one anchored answer from a different CLI — or into the caller's fallback when no member can run.

The runner is `scripts/cross-family.sh` in this skill's folder (`bash <this skill's folder>/scripts/cross-family.sh …`); below, `cross-family.sh` names it. Outside Claude add `--lead <codex|agy|cursor|opencode>`. `--help` lists every flag.

## Skip when

- The pool is off and the user did not ask to set it up — the caller runs its fallback (step 5).

### 1. Resolve the pool

`cross-family.sh --pool` prints the resolved pool and why each member is in or out.
- The pool is opt-in and machine-wide, set in `~/.rolepod/config.json` under the `pool` key: run `--pool` first to see what is in force. An unset key or `pool.cross-family: "off"` = off.
- A wide-effort session (the CLI's maximal-delegation setting; `using-rolepod` `references/fanout-<cli>.md` names it) runs no cross-family member: every kind takes its pool-off path. An explicit user ask for another CLI's opinion still runs.
- Only the Lead's own CLI is excluded. The model family is recorded as information, never a filter: a member on the Lead's vendor still counts, and a member reporting no family is a FULL external pass.
- The user asked to set up or change the pool → step 6 first.
- The user asked for another CLI's opinion and the pool is off → say so, answer via step 5's fallback, offer step 6 once; write no file without their yes.
- Cloud surface (`--pool` says `surface: cloud`; a run exits 5 `ROLEPOD-XFAM unavailable`) → one CLI on the host, a limit, not the user's choice: step 5's fallback, the record says `NOT RUN — cloud surface`; never offer step 6 or a pool.

Done when: at least one usable member is listed, or the pool is off / empty and step 5's fallback is named.

### 2. Write the brief

The brief file is the member's whole world: cold context, never a pointer to the session or the plan file.
- Write the brief and any diff to attach outside the work tree (`${TMPDIR:-/tmp}`): a file inside it lands in the next `git add -A` and in the reviewer's live tree. Delete them once the runner returns — a detached job keeps its own copy.
- Every kind: the intent in one sentence, the acceptance criteria, the settled decisions, the risk profile, the claimed behaviours to trace.
- critique: the draft spec plus the Q&A ledger — every question already asked, numbered, with its answer. An incomplete ledger brings back questions the user already answered.
- consult: the attempt ledger — symptom, repro command, each failed fix and why it failed, the suspect code inline — and the one question.

The runner adds the kind's framing (review: one axis per lens or `--adversarial`; see `convening-code-review` for the pool-on round 1 routing), the verdict contract and the time budget itself. Cross-family's lens or adversarial argument is a reviewer protocol, not the `workflow.mode` intensity.

Done when: the brief file exists and a stranger could act on it alone.

### 3. Run the kind

| Kind | Fires when (the caller owns this) | Command | Mode |
|---|---|---|---|
| review | round 1, pool on: one run per lens (`--lens spec`, `--lens standards`); Full R4 adds `--adversarial`; see `convening-code-review` for routing | `--kind review [--lens spec` or `--lens standards` or `--adversarial] --brief <brief> --attach <diff> --detach` | background job |
| critique | `write-spec` step 5 owns the trigger; no `write-spec` → only when the user asks | `--kind critique --brief <draft+ledger>` | foreground, 10 min |
| consult | `debug-issue` after 2 failed attempts | `--kind consult --brief <ledger>` | foreground, short budget |

**The user named a CLI** ("a second opinion from codex") → run the pool in its order and say which member answered. When the named CLI is not first, say so and offer to reorder the pool (step 6).

**review**
- Attach `git diff HEAD` for uncommitted work (staged + unstaged) or `git diff <base>...HEAD` for a committed branch.
- `--cached` alone is a slice: the runner refuses it while the same files carry unstaged edits. `--partial-ok` only when the user asked for the staged part.
- Pool on at R2-R4: each lens runs as its own external (two runs, same pool order, same frozen diff). Full R4 adds the external adversarial pass. Round 1 only; see `convening-code-review` for the routing rule.
- Round 2+ is the internal re-check in `convening-code-review` Fix-verify, never a new external round.
- Its verdict, APPROVED or REJECTED, completes the pass; a REJECTED external is never re-run for an APPROVED. An external adversarial pass runs only in `full` mode.
- The diff stays frozen until the last reviewer returns: no edit to its files, no `git stash` / `reset` / `checkout`.
- Then do the next task outside the diff. ONE `cross-family.sh --collect <job-id> --root <git-root>` — it waits; its report joins the round's other reports.

**critique**
- The member returns every material item, no cap, ranked by implementation risk: `QUESTION` (only the user can decide), `AMBIGUITY` (quoted wording two engineers would read differently), `MISSING` (an acceptance criterion, failure mode or edge case with no "proven by") — or `NO FURTHER QUESTIONS`.
- Once per spec, and the triage of its items → `write-spec` step 5 (the caller's rules); no `write-spec` → hand the ranked items to the user, never re-run it on a revised draft, never block the spec.

**consult**
- FOREGROUND, short budget — a stuck loop needs the answer now. The pool's `reviewer.consult` order (`references/pool.md`; unset → the `review` order) puts the fast member first.
- No usable member → the vertical fallback (`debug-issue` Second opinion item 2 holds the recipe); no `debug-issue` → the Lead's own CLI on a model other than the running one, strongest first. It never counts as a cross-family pass.

Done when: the kind ran in its mode, or the runner returned an exit for step 4.

### 4. Read the return

The receipt is the last stdout line: `ROLEPOD-XFAM ok kind=<k> cli=<cli> family=<family> raw=<path> secs=<n>`.
The runner ran the member on its own default model — review / consult / critique read-only — in a clean room (`ROLEPOD_BRAIN_SILENT=1`), and anchored the output under `.rolepod/evidence/external/` with its phase-log line.
- A review counts only with its `VERDICT:` line. PARTIAL or no verdict → kept as `*.partial.txt`; the chain moves to the next member.
- Consult and critique answers marked PARTIAL still count.
- A non-zero exit: `--help` lists exits; 2 = fix the command; 3, 4, 5 = step 5's fallback; 6 = `--collect` it later; 7 = send the whole diff, never a slice; 8 = `--collect` or `--kill` the live job first.

Done when: the answer is in hand with its receipt, or the exit is mapped to step 5.

### 5. Hand back

- Called by a skill → return to that step: review → the report path and verdict; critique → the ranked items; consult → the opinion.
- Pool off, empty or failed → the caller's fallback, with the reason for its record:
  - review → the internal strong reviewer;
  - critique → skip, or a model other than the Lead's when the user asked;
  - consult → the vertical fallback (step 3's consult line), else stop and ask the user before another fix (`debug-issue` Second opinion item 4).
- Called alone → report to the user: the member, its verdict or answer, the raw path, and the next move you recommend.

Done when: the caller or the user holds the answer or the named fallback.

### 6. Set up the pool — on request only

The user asks to set up, enable or change cross-family, in any wording or language. `cross-family.sh --setup` lists the installed CLIs (one → nothing to set; say so); ask ONE question — which CLIs review, in order, the Lead's own CLI included (skipped at run time; no → `none`) — then `cross-family.sh --setup review="…"` and show `cross-family.sh --pool`.
Hand-editing → `references/pool.md` (the `pool` JSON shape, per-kind order, `stall=`; precedence); no `references/pool.md` → change it only through `cross-family.sh --setup review="…"`, never by hand.

Done when: the file is written and `--pool` is shown to the user.

## Guardrails

- Every external call goes through the runner so it is anchored. Never a hand-rolled CLI call, a hand-typed evidence line, or a model / effort flag on a member. Never pin a vendor model name in a skill or plan — the routing layer resolves them.
- The user owns the pool. Never enable, widen or re-ask it unprompted.
- Member order, `--all` → `references/review.md`.

## Next phase

- Called by a skill → back to that skill's step with the answer or the fallback.
- Called alone → the report is the deliverable; review findings to fix → `convening-code-review` Fix-verify.
- If `convening-code-review` is not available, or `scripts/cross-family.sh` is missing from this skill's folder, hand the user the report or the caller's fallback from step 5.
- No other skill available → stop with the receipt path, the raw path and the verdict.
