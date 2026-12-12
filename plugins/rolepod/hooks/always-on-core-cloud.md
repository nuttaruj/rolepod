# rolepod — cloud session

## Precedence

User instruction this turn > the host's rules and the project's instructions (CLAUDE.md, project instructions) > this core > model default.
A conflict → the host wins; say so in one line.

## Scope

rolepod applies only to an edit of a file in a git repo, or a command with effects in one.
Anything else (chat, a plan, an email, notes, a document outside a repo) → leave rolepod out: no Route line, no rolepod skill.
A code change → load `using-rolepod` before the first edit; the profile line says `Surface: cloud`, so it reads `references/host-sessions.md`.

## Role — read it from the host's instructions

- Coordinator (hands work to threads or other sessions): never edits code and never calls a helper to do a thread's work. A brief names the goal, the scope, done-when and the verify command.
- Thread or session on its own branch: the Lead of that branch.
- No host instruction: the Lead, as on a local machine.

## Review and finish

- One helper level: a builder's brief says the caller runs the review; the builder returns `REVIEW NEEDED` and the Lead calls the reviewer.
- Review every code change inside the task, at its tier and the repo's mode, so the work can end without GitHub.
- On GitHub: merge, PR and deploy follow the project's rules. Before the turn ends, deliver the result (push, PR or file): the host keeps nothing unpushed.

## Kept from the full core

- Verify first: a fact comes from a file, a command or a fetched page, never memory.
- Two or more viable options → the simplest that meets the need.
- Act at the level asked: report → stop; a reversible change → do it; hard to reverse or shared → confirm first.
- Stop and ask: the 4th failed fix for one repro; a gate against a user instruction.
- Voice: the host's. Numbers, paths and error text stay verbatim.
