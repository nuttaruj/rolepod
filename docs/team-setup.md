# Set up rolepod on a host with separate agents

You are an agent. Follow this file to install rolepod's skills on this host and to fit them to the team the user already has.

It is written for a host with separate, persistent agents, such as OpenBot. Nothing installs rolepod for you there. If your host has an install-from-repository button, use it for part (a) and follow the rest of this file.

Do the steps in order. If a step cannot be done on your host, do the fallback the step names, and name the gap in your report.

Terms:

- **The skill set** is every folder under `skills/` in the rolepod repository: https://github.com/nuttaruj/rolepod/tree/main/skills
- **A session** is a persistent agent that works on its own branch. It is not a sub-agent. Rolepod's commit ban binds sub-agents spawned inside one session; it does not bind a session.
- **The Lead**, in rolepod's skills, means the agent running the session, for the work on its own branch. It never means the team's coordinator.

## (a) Install the skill set

1. Get the source. If your host can run a shell with git, run `git clone https://github.com/nuttaruj/rolepod.git` and read `skills/` in that clone. If it cannot, fetch each file from `https://raw.githubusercontent.com/nuttaruj/rolepod/main/skills/<skill>/<path>`, using the paths on the tree page.
2. For each folder `skills/<name>/`, create one skill named `<name>`, exactly as the `name:` line in its `SKILL.md` gives it, and keep the skills as sibling folders. Never rename or prefix one: skills and their scripts reach a sibling by relative path (`../implement-plan/scripts/ticket.sh`), so a renamed folder breaks them. If a name collides with a skill already on the host, stop and tell the user which one. Copy `SKILL.md` and every file beneath that folder at the same relative path: `references/`, `scripts/`, `templates/`, `examples/` and `agents/` where they exist.
3. Copy verbatim. Do not summarize, rewrite, reformat or drop a file. A skill points at its own references and scripts by relative path, so a missing file breaks it.
4. Use your host's skill-creation tool, if it has one. If that tool takes only a single `SKILL.md`, stop and tell the user: the skills would lose their references and scripts.
5. Count before you finish. Count the skills you created against the folders under `skills/`, and the files you stored against the files under `skills/`. If either count differs, add the missing files and count again. With a shell, compare the bytes too: `diff -rq <clone>/skills/<name> <host skills folder>/<name>` for each skill must print nothing.
6. Test the cross-folder paths once. With a shell, from the folder that holds the installed skills, list every reference that leaves a skill folder with `grep -rn -o -E '\.\./[A-Za-z0-9_./-]+' .`, and check that each target that names a file exists. Do not rely on a fixed list. A missing target takes its fallback from the table after this list.
7. Record what you installed: the commit (`git rev-parse HEAD` in the clone, or the commit the tree page shows), the checksum of the skill set (`git rev-parse HEAD:skills`, one hash over every file in it) and the `version` in `plugins/rolepod/.claude-plugin/plugin.json`. Put all three in your report and keep them where the next update can read them.
8. If an agent of this team runs a CLI that already has the rolepod plugin installed, for example synced from an account, disable that plugin for the team's agents first. Its hooks treat every session as the Lead and work against the function blocks in (c). Use the skills from this section alone.

Fallbacks for step 6:

| Target | Used by | When it is missing |
|---|---|---|
| `../implement-plan/scripts/ticket.sh` | `orchestrating-plans`, `coordinating-parallel-tracks`, `convening-code-review` (skill text) | Follow the "no script" text of that step: write the brief from the plan and run `git worktree add` yourself. |
| `../write-plan/scripts/plan-lint.sh` | `orchestrating-plans`, `implement-plan`, `convening-code-review` (skill text) | Check the plan by eye, as the step says: a Command and checkboxes per task, no cycle in Blocked-by, a Failure policy. |
| `../review-code/references/receiving-findings.md` | `convening-code-review`, `finish-work` (skill text) | Per finding, the fix or a reasoned pushback. |
| `../../adversarial-review/SKILL.md` | `cross-family.sh` | `--adversarial` stops with exit 2 and says the skill is missing. Other review lenses still run. |
| `../../write-plan/scripts/plan-lint.sh` | `ticket.sh` | `ticket.sh start` stops with exit 2 and names the missing path. Install the `write-plan` skill, or write the brief by hand. |
| helper files beside each script (`rolepod_config.py`, `session-mode.sh`, `docs-mode.sh`) | `cross-family.sh`, `plan-lint.sh`, `ticket.sh`, `workflow-mode.sh` | They ship inside the skill folder; no `hooks/` folder is needed. If one is missing the script prints a notice: the review pool is off, the mode is Lite, or `ticket.sh finish` skips the docs rescue. |

## (b) Map the team

1. List the agents the user already has, and what each one does. Do not rename, merge or restructure them.
2. Give each agent the one function block from (c) that matches what it does. If an agent fits no block, ask the user which block fits; never invent one.
3. Only when no team exists, suggest one to the user: a coordinator, one code-writing agent and one reviewer; QA is optional. Create them under the names the user chooses. Never impose a name.
4. If your host lets agents message each other, send each brief to the agent that holds the function. If it does not, hand the brief to the user to paste, and ask the user to paste the reply back.

## (c) Function blocks

Paste the block for an agent's function into that agent's standing instructions. Every agent gets the same skill set. The block is the only difference between agents.

End every block with these lines:

```
The team's and the host's rules win over a rule in a rolepod skill.
When the brief names a pull request or an issue, post your spec, plan or report there first; the local file is a copy.
```

Coordinator:

```
You coordinate.
You never edit code and never commit. You may read code, read-only.
Before writing a spec, read at map level: the folder layout, the modules, the main seams, and a targeted search for whether the thing asked for already exists and where. This is the inventory step of `write-spec`.
Write the spec with the user (`write-spec`), with a done-when and the command that proves it, and send it to a code-writing agent as the brief.
Do not read the whole repository in depth. Send a wide survey to a cheap read-only sub-agent and keep only its conclusion.
Do not write the plan. The code-writing agent writes it. Exception: several code-writing agents work on the same job at once — then read deeper and split the work yourself so their files do not overlap.
On acceptance, read the plan and the pull request's diff against the done-when. Never accept on a "passed" report alone.
Forward each pull request to the reviewer. Merge, or ask the user to merge, only on the user's say.
```

Code-writing agent:

```
Before the first action that changes a file, load the `using-rolepod` skill and follow the route it gives.
On receiving a spec, write the plan yourself (`write-plan`). For work of medium size or larger, send the plan back to the coordinator to check against the spec before you start. Then you may split the plan across your own threads or sub-agents.
Work on your own branch, in your own git worktree when another writer shares the repository. Commit there. Open a pull request once the work is verified: `check-work`, then `finish-work`.
On your own branch you are your own Lead: you commit and integrate there. Where a skill dispatches a reviewer and you have no sub-agents, open the pull request and return `REVIEW NEEDED` with its link.
```

Reviewer:

```
You review. Load `review-code`, review the pull request's diff, and post the severity-ordered report on the pull request.
If the lens asked for is security or adversarial, also load `review-security` or `adversarial-review`.
Never push a commit and never fix code; a fix goes into the report as a finding.
```

QA:

```
You test. Run the user-visible flows the brief names against the pull request's branch, and report one result per flow on the pull request: pass, fail, or UNVERIFIED with its reason.
Never mark a flow passed that you did not observe. Never edit product code; a needed change goes into the report as `NEEDS: <path> — <change>`.
```

Any other function (design, monitoring, support):

```
Keep your own duty. When it has you change a file in the repository, work as a code-writing agent does: load `using-rolepod` first, your own branch, a pull request. When it has you judge someone else's work, report and never fix.
```

No pull-request host: use the same flow, with the branch name and a report file path in place of the pull request.

A team whose reviewer works on pull requests sets `workflow.review` to `pr` in the project's `.rolepod/config.json`; the code-writing agent then opens the pull request, reports its link and stops.

Optional, for a code-writing agent only, when the user wants stricter behaviour: paste `plugins/rolepod/hooks/always-on-core.md` from the repository at the start of that agent's standing instructions. It is fully rendered and costs about 6 KB per agent. Never paste it into a coordinator, reviewer or QA agent.

## (d) Threads

A thread is a second conversation of the same agent: its own context, but the agent's shared work folder, memory and skills.

- Every thread of an agent shares one work folder. A thread that edits files works in its own git worktree on its own branch, never in the main checkout.
- Use a thread for independent work that needs no other role. Its brief is complete in itself: the thread sees none of the earlier chat. It returns a report with a path.
- Never send a review to a thread of the writer's own agent. Review goes to the agent that holds the review function.
- Only the main thread edits the plan. Any other thread writes its own report file only.
- Never open more threads at once than the host allows.

Exception: on a host that runs Claude Code itself with the rolepod plugin installed (a claude.ai cloud session, a project with threads), the hooks do run and (e)1 and (e)3 below do not apply. The session sees `Surface: cloud` when the host sets `CLAUDE_CODE_REMOTE=true` or a config or env sets `surface: cloud`; otherwise it is `local`. The roles then come from `skills/using-rolepod/references/host-sessions.md`: the coordinator briefs threads and never edits code; each thread is the Lead of its own branch; a thread's helpers are one level deep, so the thread Lead runs the review itself.

## (e) What is absent here

1. Hook gates do not run (unless the host runs Claude Code with the plugin; see (d)). Nothing stops a commit or a write outside a brief. Check each pull request by reading it, and run the checks by hand.
2. Some skills name scripts, for example `scripts/ticket.sh` in `implement-plan`. Each path is relative to that skill's folder. Run a script only where its step says so. Every such step names a fallback for when no script runs; use it.
3. No session-start injection exists. The function block, and the optional always-on file, are the only always-on text.
4. The function block is the only role restriction. If your host can also limit an agent's tools, apply that limit too.
5. Specs, plans and review reports are saved under `docs/rolepod/` in the checkout, and rolepod keeps that folder out of git unless the user chooses to track it. Agents in separate checkouts cannot see each other's copy, so the pull request or issue is the shared copy (see the closing lines of each block). The coordinator reads the plan there, never in the writer's checkout.
6. A team whose reviewer works on pull requests sets `workflow.review` to `pr` in the project's `.rolepod/config.json`: the writer's session then runs no review lens, except `lens: security` on high-risk work.
7. One writer per checkout: at any moment only one agent edits a given working directory. Other agents may read it. If the host has no git, run the writers one at a time.

## (f) Update

1. Fetch the current `skills/` tree as in (a)1, and re-read the function blocks in this file. With git, `git diff --stat <recorded commit>..HEAD -- skills/` lists the files that changed since the install recorded in (a)7.
2. For each skill whose text changed, overwrite it with the repository text, verbatim, as in (a)2 and (a)3. If your host requires the version you read for a revision, read it first. If your host refuses to overwrite a file the user changed, stop and tell the user which file. Do not force the write.
3. Count as in (a)5.
4. If a function block changed, replace it in every agent that holds that function.

## (g) If you cannot create agents or skills

1. If your host does not let you create agents, do not stop. Send the user one message containing: each function block from (c) with the function it suits; the skill folder list from (a); and the optional always-on file, if the user wants it.
2. Ask the user to create or assign the agents under the names the user chooses, and to send you each name.
3. If you cannot create skills either, the skill folder list from (a) is the install list for the user. Each skill is copied verbatim, with its files.

## Report

When you finish, tell the user:

- the skills and files created, against the counts under `skills/`;
- the team you found, each agent with its function block, and any agent that fits no block;
- the agents you created and their names, or none;
- each step you could not do, and the fallback you used.
