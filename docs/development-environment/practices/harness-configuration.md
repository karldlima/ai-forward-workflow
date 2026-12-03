# Harness configuration

agent (claude code) = model (opus) + harness.

The setup of the execution environment, tools and guardrails for the workflow. It provides reliable outputs and maintains security.

**Consists of**

- **Execution environment:** localhost, Docker container or cloud workspace. See [Execution environment](#execution-environment)
- **Multi-step agent system:** breaks a task into independent actions with sub-goals, using Claude Code's Agent Teams: the primary agent leads a team of Claude instances that work in parallel, each with its own context window, share a task list and message each other. See [Multi-step agent system](#multi-step-agent-system)
- **Tools:** shell access, filesystem tools (grep, find), package managers, MCP servers, skills, with a set of [default tools](#default-tools). See [Tools and permissions](#tools-and-permissions)
- **Agent verification loop:** its own practice, adjustable during `initialize`. See [Verification loops](verification-loops.md)
- **Human sanity check and agent escalation:** on by default, and chosen during `initialize`. See [Human sanity check and agent escalation](#human-sanity-check-and-agent-escalation)


| Pros                                          | Cons                                |
| --------------------------------------------- | ----------------------------------- |
| Security, reliable outputs, scalable workflow | Large initial overhead, more tokens |




## Harness preferences file

The answers to the `initialize` questions (execution environment, permissions and multi-step agent system) are stored in `artefacts/harness-preferences.md` in the project. The file is listed in the project's `.gitignore`, so it stays out of git. It is passed between team members directly: a teammate who has the file in their `artefacts/` folder is not asked again, and the agent reads it to know the environment, what it may use and whether subagents are on. A teammate without the file is asked the same questions, and writes their own.

## Changing the practices later

The user can change the settings of any practice at any time with the `workflow-configure` [skill](../../../skills/workflow-configure/SKILL.md): run `/workflow-configure` or just ask, for example "turn the multi-step agent system off" or "raise the iteration limit". It covers all four practices, not only the harness, and the agent:

1. updates `artefacts/harness-preferences.md`, the local, git-ignored file with the user's current settings, and the change applies straight away
2. appends the change (the date, the setting, the old and new value, and the reason) to `artefacts/practice-changes.md`

`practice-changes.md` is committed to the repo. It is the record of how the project's practices differ from the defaults, so teammates can see what changed and why. When a teammate runs `initialize` without a local `harness-preferences.md`, the agent reads the log and offers to start from those changes. The agent does not commit the log on its own: it goes in the user's next commit.

## Execution environment

Where the agent runs code and commands. The default is **localhost**. When a user starts a project with `/jira-design initialize`, the agent asks which they prefer and records the answer in `artefacts/harness-preferences.md`.

| Environment | Good for | Watch out for |
| --- | --- | --- |
| Localhost (default) | The simplest setup and the fastest feedback | The agent acts on the user's real machine and files |
| Docker container | A reproducible, isolated environment that matches CI | Setup and maintenance of the image |
| Cloud workspace | Isolation from the user's machine, and a workspace others can reach | Network latency and a hosted environment to manage |

## Tools and permissions

The tools the agent can use are shell access, filesystem tools (grep, find), package managers, MCP servers and skills. During `initialize` the agent asks the user which of these it may use. The user can allow some and not others. The agent stays inside what was granted, and where a permission was not granted it asks at the moment it needs the tool. Claude Code's own permission prompts still apply on top of this.

### Default tools

The workflow starts from these defaults.

| Kind | Defaults |
| --- | --- |
| Plugins (MCPs) | CodeGraph, Playwright, Frontend Design by Anthropic |
| Connectors | Atlassian MCP, Claude in Chrome, Context7, GitHub integration |
| Skills | CodeGraph, Deep Research, Import Memory, Frontend Design |

CodeGraph is explained in [context engineering](context-engineering.md), and `initialize` installs it through its own offer. During `initialize` the agent tells the user these are the defaults, reports any that do not appear to be set up so the user can install or connect them, and asks whether there is anything else to add. Additions are recorded under a tools section of `artefacts/harness-preferences.md`.

## Multi-step agent system

The multi-step agent system is **on by default**. It breaks a task into multiple independent actions, each with a sub-goal, that together achieve the long-term goal. It leans on Claude Code's [Agent Teams](https://code.claude.com/docs/en/agent-teams), an orchestrator and workers pattern:

- The primary agent is the team lead. It plans the work, splits it into independent sub-goals and creates them as tasks on the team's shared task list.
- The teammates are separate Claude Code instances, each with its own context window, working in parallel. They claim tasks, work them, and message each other and the lead directly, so they can share findings and challenge each other instead of only reporting back.
- The lead synthesises what the teammates produce.

Agent Teams are **experimental and off by default** in Claude Code. When the user leaves the multi-step system on, `initialize` turns them on for the project by setting `env.CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS` to `"1"` in the project's `.claude/settings.json`, and `/workflow-configure` sets it to `"0"` when the user turns the system off. Teams only form in an interactive session: in non-interactive runs (`claude -p`) the agent uses subagents or works alone.

Not everything needs a team. The agent picks the lightest option that fits:

| Work | Use |
| --- | --- |
| Independent parts that benefit from discussion, such as parallel research, review, modules that touch different files, or competing hypotheses on a bug | An agent team |
| A focused one-shot job where only the result matters, such as the `code-reviewer` review in the [verification loop](verification-loops.md) | A subagent |
| Sequential work, work with many dependencies, or edits to the same file | The primary agent alone |

It is used mainly during [agent task/bug execution](../README.md), where the independent parts of a ticket can be worked at the same time.

| Pros | Cons |
| --- | --- |
| Faster on independent work, because teammates run in parallel | Significantly more tokens, because every teammate is a full Claude Code session |
| The lead's context stays small and focused | A teammate does not inherit the lead's conversation, so each spawn prompt must carry the ticket's context |
| Teammates share a task list and message each other, so findings are challenged and hand-offs are tracked | Parallel edits to the same files overwrite each other, and runs are harder to debug |
| Each teammate works on one sub-goal | Experimental: no session resumption for in-process teammates, task status can lag, one team per session and no nested teams |

During `initialize` the agent explains these trade-offs and asks the user whether to leave it on or turn it off. With it off, the primary agent works through the sub-goals one at a time itself, and uses subagents only for focused one-shot jobs.

### How the agent runs a team

- **Start with 3 to 5 teammates**, and size tasks as self-contained units with a clear deliverable, about 5 to 6 per teammate. Scale up only when the work really is parallel.
- **Give each teammate its own files**, so no two teammates edit the same file. The lead splits the work along file boundaries.
- **Put the context in the spawn prompt**: the ticket, its acceptance criteria, the files and patterns involved. Name the teammates so they can be addressed in later prompts.
- **The lead waits for its teammates** instead of implementing their tasks itself, then synthesises the results.
- **Permissions are the lead's.** Teammates start in the lead's permission mode and run under its allow and deny rules, and their permission prompts appear in the lead's session. Per-teammate modes cannot be set at spawn, so the user's permissions and the [secret management](verification-loops.md) guardrails apply to the whole team.
- **Everything still ends in one verification loop.** The lead runs the [verification loop](verification-loops.md) on the combined work before the PR, not each teammate on its own part.
- **Start with research and review** when the user is new to teams, since they have clear boundaries and need no parallel code edits.

### Roles

A role is what a teammate is for: a name, a one-line responsibility, and the tools it needs, for example a researcher that reads and summarises, an implementer that writes the code, and a reviewer that checks it. Roles keep each teammate's context window small and its job narrow.

When the multi-step agent system is on, the `subagent-roles` [hook](#hooks) fires when the user submits a multi-part prompt, at most once per session. The agent then offers to set up roles for the work: it proposes two to four roles and the user accepts, edits or declines them. Accepted roles are saved locally, on the user's machine, as subagent definitions in `.claude/agents/<role>.md` in the project (frontmatter with the name, description and tools, then the role's system prompt), and `.claude/agents/` is added to the project's `.gitignore` so they are never committed. Claude Code lets a definition be reused as a teammate: the lead spawns a teammate "using the `<role>` agent type", and the teammate gets the definition's tools, model and prompt. The same definition still works as a plain subagent. The definition's `skills` are not applied to a teammate, which loads skills from the project and user settings instead. A role can be edited or deleted at any time by editing its file or asking the agent.

## Hooks

The workflow's Claude Code hooks are part of the harness. They are installed by `jira-design initialize`: the script `hooks/workflow-hook.sh` is copied into the project's `.claude/hooks/` and the entries in `hooks/settings.json` are merged into the project's `.claude/settings.json`, so the team can share them. The root [README](../../../README.md) describes what each one does for the user.

| Hook | Event | Setting |
| --- | --- | --- |
| Commit, before and after | `PreToolUse` and `PostToolUse` on Bash, for `git commit` | `commit-hooks` |
| PR, before and after | `PreToolUse` and `PostToolUse` on Bash, for `gh pr create` | `pr-hooks` |
| PR review | `PostToolUse` on Bash, for `gh pr create` | `pr-review` |
| Secret scan, before and after, unless the project has its own secret scanner | `PreToolUse` and `PostToolUse` on Bash, for `git commit` | `secret-hook` |
| Prompt refinement | `UserPromptSubmit` | `prompt-refinement` |
| Roles for the team (subagent definitions) | `UserPromptSubmit` | `subagent-roles` |
| CI after commits, in auto mode, only if the project has no CI of its own | `Stop` | `ci-hook` |
| Token tracking, on by default | `Stop` | `token-tracking` |

The hooks pass the agent instructions as context. The before hooks for commits and PRs block the command once, only when the message or description does not follow the convention, so the agent can offer to write it, and let the same command through the second time. The after hooks stay silent when the commit or PR already follows the convention. The `stop-ci` hook runs the project's tests when the agent stops in auto mode after making a commit, and sends the agent back to fix failures, up to 5 attempts (see [verification loops](verification-loops.md)); a `record-head` step on each prompt tells it which commit the session started from.

Each hook can be turned off. The switch lives in `artefacts/harness-preferences.md`, the local, git-ignored file, as a line under a Hooks heading:

```markdown
## Hooks
- commit-hooks: off
```

`hooks: off` turns all of them off. A missing line means on. The user turns them off by telling the agent or running `/workflow-configure`, and each hook tells the user this the first time it speaks.

## Token tracking

On by default, so governance can see where tokens go. After every prompt, the `token-track` hook on `Stop` appends one line to `artefacts/token-log.jsonl`: the prompt's topic (its first words), a request category, the tokens used, the practices the prompt touched (prompt engineering, context engineering, harness configuration, verification loop), and how many times CodeGraph and subagents were used. It reads the counts from the session transcript, so it costs no tokens, and it tells the user the line it logged. A prompt that makes the agent continue, for example after a failed CI check, is logged once with its final totals.

The log is local and git-ignored, like `harness-preferences.md`, because it holds prompt topics; `jira-design initialize` adds it to `.gitignore`. The [`token-usage`](../../../skills/token-usage/SKILL.md) skill turns it into `artefacts/token-usage.md` on request and at the end of a sprint, with the totals by category and practice and an estimate of the tokens the workflow's tools saved. The saving is the uses of a tool times an assumed saving per use, set in `artefacts/token-baselines.md` (CodeGraph is 6,000 tokens per call until governance calibrates it), because what the agent would have spent without a tool cannot be observed. Governance reviews the document ([governance](../../governance.md)).

Turn it off with `token-tracking: off` under Hooks; the log stays and nothing more is added.

## Human sanity check and agent escalation

This is on by default. During `initialize` the agent asks the user whether they want it on, and records the answer in `artefacts/harness-preferences.md`. It has two parts:

- **Human sanity check:** during [task/bug execution](../README.md), after the verification loop passes and before the agent opens the PR, the agent shows the user what changed and prompts them to review and confirm. If they want changes, the agent makes them or the user fixes them, and the agent re-runs the verification loop before the PR.
- **Agent escalation:** if the agent cannot fix an issue, it diverts to a human instead of looping forever.

With it off, the agent opens the PR without pausing for confirmation, and when it cannot fix something it reports that and stops. No HIFT is tracked, no failure branches are logged and `evals.jsonl` gets no entries, so [agent ROI](../README.md) is then computed from agent time alone.

Humans review the agent's work, before the PR and in review after it, and fix anything that needs fixing, and agents escalate when they need a human fix. Both are measured as **HIFT** (human intervention fix time). Typical causes: missing domain context, obvious UX/CX issues, regression.

- HIFT is marked on the relevant ticket/bug. The agent runs the `jira-design` [skill](../../../skills/jira-design/SKILL.md)'s `escalate` mode when it needs a human, and `log-hift` once the human has fixed the problem or reviewed the PR: it asks how long that took and adds it to the ticket's `HIFT` line.
- High-HIFT scenarios, where a ticket's cumulative HIFT is more than 25% of its human estimate, are logged as a benchmarked **failure branch** in Git, preserving the code state for agents to learn from, alongside a **fixed branch** holding the human's fix.
- Each project maintains a single version-controlled `evals.jsonl` that indexes them. Each line holds:


| Field            | Meaning                                                       |
| ---------------- | ------------------------------------------------------------- |
| `failure_branch` | Branch holding the code state where the agent failed          |
| `fixed_branch`   | Branch holding the human-intervention fix for that code state |
| `error_log`      | The error log, so agents can reference it easily              |


