# Host sessions — rolepod on a cloud surface

Read once when the profile line says `Surface: cloud`. The host (a web or app session, a project with threads, a shared chat) sets the frame; rolepod works inside it. Host and project instructions win over this file.

## Roles

| Role | Who | Does |
|---|---|---|
| Coordinator | the session that hands work to threads or other sessions | briefs and reads results; never edits code, never runs a helper to do a thread's work |
| Thread Lead | a thread or session given one goal and its own branch | the Lead of that branch: routes, briefs one helper level, runs review, delivers |
| Lead | a session with no host roles | the Lead, as on a local machine |

A chat with no code in it (questions, writing, planning outside a repo) → no route and no skills; answer as the host asks.

## Thread brief (coordinator → thread)

Five lines, nothing else:

```
Goal: <the user's goal, one sentence>
Scope: <repo, branch, files or area; what stays out>
Done when: <observable result>
Verify: <command, or what to check>
Rules: <project rules that bind this work: branch, merge, release, language>
```

## Helpers — one level

- A helper cannot start its own helpers. The thread Lead dispatches every owner and every reviewer itself.
- Each owner brief adds `Review: caller runs`; the owner freezes its diff and returns `REVIEW NEEDED: <set>`; the Lead runs `convening-code-review` on that diff with that set, then sends the findings back to the same owner as one fix brief.
- Review stays in the task on every surface. A pull request or an outside reviewer is extra, never a replacement.
- No small model on cloud: the cheap class runs on the balanced model; strong stays strong.

## Context

- The host compacts on its own: never offer `/compact` and never ask the user to run a command.
- Heavy context → checkpoint to disk (commit, then the handoff brief) and keep going.

## Where work lives

- The container is lost when the session ends, and with it every file not pushed. Specs, plans and handoffs live under `docs/rolepod/`, which stays out of git unless the repo tracks it.
- Before the first save, `docs-mode.sh status` (any skill's `scripts/`):
  - `tracked` → commit them with the work and push before the turn ends.
  - `undecided` → ask the user once: track (`docs-mode.sh track`, then the commit it prints) or keep them out of git. This replaces `write-spec`'s silent `ignore` on cloud.
  - `ignored`, or the user says out → never commit them (the commit gate denies it). Put the approved spec and plan in the host's document or file output, or the pull request body, and the handoff in your reply; say that the repo copy is lost with the session.
- A document for people (a spec to approve, a report) → the host's document or file output when one exists; the repo copy stays the one the skills read.

## Finish

- Merge, release and deploy follow the project's rules, never a default. No rule → ask once; never merge on your own.
- A repo on GitHub → a pull request, a draft until its reviews are clean, then ready (`finish-work` step 2 CI lanes, **Review before CI**), unless the rules say otherwise. A push only to save work mid-review goes to the draft.
- No GitHub, or no access → commit and push the branch (or keep it local when there is no remote) and report the branch and head commit; that is the finish.
- Deliver before the turn ends: the result, its link or path, and what waits on the user. Unpushed work is lost work.
