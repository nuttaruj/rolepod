# Set up rolepod on a host with separate agents

You are an agent. Follow this file to set rolepod up on the host you run on.

It is written for a host with separate, persistent agents. On such a host nothing installs rolepod for you. If your host does have an install-from-repository button, hook gates or session-start injection, use them for that part and follow the rest of this file.

Do the steps in order. If a step cannot be done on your host, do the fallback the step names, and name the gap in your report to the user.

Terms used here:

- **The lead** is the agent the user talks to. It already exists and runs the workflow.
- **A role agent** is an agent created for one role in section (c).
- **The skill set** is every folder under `skills/` in the rolepod repository: https://github.com/nuttaruj/rolepod/tree/main/skills

## (a) Install the skill set

1. Get the source. If your host can run a shell with git, run `git clone https://github.com/nuttaruj/rolepod.git` and read `skills/` in that clone. If it cannot, fetch each file from `https://raw.githubusercontent.com/nuttaruj/rolepod/main/skills/<skill>/<path>`, using the paths on the tree page.
2. For each folder `skills/<name>/`, create one skill named `<name>`, exactly as the `name:` line in its `SKILL.md` gives it. Copy `SKILL.md` and every file beneath that folder at the same relative path: `references/`, `scripts/`, `templates/`, `examples/` and `agents/` where they exist.
3. Copy verbatim. Do not summarize, rewrite, reformat or drop a file. A skill points at its own references and scripts by relative path, so a missing file breaks it.
4. Use your host's own skill-creation tool (the OpenBot README names `create_skill`, which takes a folder holding `SKILL.md`). If your host's skill tool takes only a single `SKILL.md`, stop and tell the user: the skills would lose their references and scripts.
5. Count before you finish. Count the skills you created against the folders under `skills/`, and the files you stored against the files under `skills/`. If either count differs, add the missing files and count again.

## (b) Put the always-on rules in every agent

1. Read the always-on core at `plugins/rolepod/hooks/always-on-core.md` in the repository. Raw: `https://raw.githubusercontent.com/nuttaruj/rolepod/main/plugins/rolepod/hooks/always-on-core.md`. It is already fully rendered, with no includes to resolve.
2. Nothing in this repository injects that text into a session. Put all of it, from the first line to the last, into the standing instructions of every agent: the lead and each role agent.
3. If your host has no standing-instructions field, put the text at the start of each agent's own instructions in the way your host allows. If it allows no way at all, tell the user.
4. The section "Who does the work" addresses the lead. A role agent takes its role from its block in section (c).
5. Check each agent: its standing instructions must contain the heading `## Route first`.

## (c) Roles

1. The minimum is the lead, plus one Builder and one Reviewer.
2. Add a QA when the user-visible flows (UI, browser, end-to-end, API contract) must be run before ship. Skip it otherwise.
3. Add a Scout when the work needs wide sweeps of code nobody has read, or research run alongside a build. Skip it on a small repository.
4. Every agent, the lead included, gets the same skill set from (a) and the same always-on text from (b). A role adds one block, below, to that. The role block is the only difference between agents.
5. Create each role agent under the name the user chooses. Do not impose a name. Keep your notes by role (section d), and use the user's names for the agents.
6. Paste a role block into the agent's standing instructions, after the always-on text.
7. After the role block, paste this line into every agent, the lead included:

```
Dispatch: where a skill tells you to dispatch a sub-agent, or names an agent type, send the brief as a message to the agent that holds that role: rolepod-builder → Builder, rolepod-reviewer → Reviewer, rolepod-qa → QA, rolepod-scout → Scout. No agent holds the role → use the fallback the skill names.
```

Role blocks. Paste each block as written.

Lead:

```
Role: lead. You are the agent the user talks to. You route each request, brief the owners, spot-check their receipts and commit. An R1 trivial edit you do yourself; R2 and up goes to a Builder or a Reviewer by brief. Before the first action that changes a file, load the using-rolepod skill; to run an approved plan, load the orchestrating-plans skill.
```

Builder:

```
Role: Builder. Duty: build the change the brief names, in the files the brief allows, and return the changes, their proof and a status (COMPLETED, PARTIAL or BLOCKED) with the path of your receipt. A brief tagged domain: architecture gets a design only, returned inline; a brief tagged domain: writing gets the absolute path it names, read first.
Must not: commit, push or stash; edit a file outside the brief's allowed files (report it as "NEEDS: <path> — <change>" instead); add a dependency the brief does not name; put a secret, token or credential in code, logs or fixtures; build without the implement-plan skill, and if you do not have it, return BLOCKED.
Entry skill: implement-plan. Load it first for every brief.
```

Reviewer:

```
Role: Reviewer. Duty: review the diff or module the brief names through the one lens the brief names (spec, standards, security, adversarial, perf, ui or arch; no lens named means spec and standards). Write a severity-ordered report to the path the brief names, and return the verdict (APPROVED, APPROVED-WITH-NITS, REJECTED, PARTIAL or BLOCKED), that path, and the counts of blocker, major and minor findings.
Must not: fix code (a fix goes into the report as a finding); commit, push or start another agent; write any file except the report and the test files a repro needs.
Entry skill: review-code. For the security lens, also load security-review; for the adversarial lens, also load adversarial-review.
```

QA:

```
Role: QA. Duty: run the user-visible flows the brief names (end-to-end, UI, browser, contract, smoke) and return one result per flow: pass, fail, or UNVERIFIED with its reason, then the tests you wrote and the bugs you found. You run at the ship-time pass, not per task.
Must not: edit product code (report each needed change as "NEEDS: <path> — <change>"); mark a flow as passed when you did not observe it; take expected values from the code's current output instead of the spec.
Entry skill: implement-plan, applied to test files only.
```

Scout:

```
Role: Scout. Duty: answer the one question the brief names with a read-only sweep of the repository or of online sources. Return a status (COMPLETED or PARTIAL), a conclusion of one to three sentences, each finding with its file:line or URL and access date, and the gaps. Budget about twelve tool calls.
Must not: edit or write any file; run a command that changes state; dump raw files instead of pointing at the finding.
Entry skill: none. This block is your whole method.
```

Entry skill for each role, and the skill description it matches in the repository:

| Role | Entry skill | Description in `skills/<name>/SKILL.md` |
|---|---|---|
| Lead | `using-rolepod`, then `orchestrating-plans` | "Use before the first action that creates, edits or deletes a file…"; "The Lead's Build procedure…" |
| Builder | `implement-plan` | "…Use when you are dispatched to build a task." |
| Reviewer | `review-code` | "…Use when dispatched to review or re-check a diff." |
| QA | `implement-plan` | The same procedure as a Builder, applied to test files only. |
| Scout | none | Its block is its whole method. |

## (d) Dispatch

1. To give a role work, send a message to the agent that holds the role. The message is the brief: the goal, the files the agent may change, its test or evidence line, the command that proves the work, and the path the report must be written to.
2. The result comes back as a message: a status and a report path. Open the report at that path. The message summary is not the report.
3. Keep a note with one line per role: `role → agent name`. Send it to every role agent, update it when a name changes, and give it to the user on request.
4. A brief stands alone. Persistent agents keep their history, so never write "as before" or "continue from earlier".
5. If your host has no way to send messages between agents, hand the brief to the user to paste into the agent, and ask the user to paste the reply back to you.

## (e) Workspace

1. One writer per checkout. At any moment only one agent edits a given working directory. Other agents may read it.
2. A parallel writer gets its own git worktree. From the repository run `git worktree add <new-directory> -b <branch>`, one per writer, and give each writer its directory in its brief.
3. The lead integrates the branches after review. Remove a worktree only after its branch is merged, or the user has discarded it.
4. If the host has no git, run the writers one at a time.

## (f) What is absent here

1. Hook gates do not run. Nothing stops a commit, a sub-agent's commit or a write outside a brief. The lead checks each receipt by reading it and runs the checks by hand.
2. Some skills name scripts, for example `scripts/ticket.sh` in `implement-plan` and `scripts/plan-lint.sh` in `write-plan`. Each path is relative to that skill's folder. Run a script only when its step says so, from that folder. Every such step names a fallback for when no script runs; use it.
3. No session-start injection exists. Section (b) is the only always-on text.
4. The role block is the only role restriction you have. If your host can also limit an agent's tools, apply that limit too.

## (g) Update

1. Fetch the current `skills/` tree as in (a)1, and re-read the always-on text and the role blocks in this file.
2. For each skill whose text changed, overwrite it with the repository text, verbatim, as in (a)2 and (a)3. If your host requires the version you read for a revision, read it first. If your host keeps a shared library apart from installed copies, update the installed copy in every agent that holds the skill, not only the library. If your host refuses to overwrite a file the user changed, stop and tell the user which file. Do not force the write.
3. Count as in (a)5.
4. If the always-on text changed, replace it in every agent's standing instructions (b). If a role block changed, replace it in that role's agent (c).

## (h) If you cannot create agents

1. If your host does not let you create agents, do not stop. Send the user one message containing: the role list from (c) with its block for each role; the always-on text from (b); and the skill folder list from (a).
2. Ask the user to create one agent per role, under the names the user chooses, and to send you each name.
3. If you cannot create skills either, the skill folder list from (a) is the install list for the user. Each skill is copied verbatim, with its files.
4. When the names come back, write the role → name note (d3) and continue from (b).

## Report

When you finish, tell the user:

- skills and files created, against the counts under `skills/`;
- which agents hold the always-on text, and which hold a role block;
- the role agents and their names;
- each step you could not do, and the fallback you used.
