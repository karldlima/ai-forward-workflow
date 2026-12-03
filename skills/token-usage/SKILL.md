---
name: token-usage
description: Generate the token usage document for the AI Forward Workflow's governance meetings from the project's token tracking log: where tokens went by request category and practice (prompt engineering, context engineering, harness configuration, verification loop), the biggest prompts, and the estimated tokens saved by the workflow's tools compared with working without them. Use when the user asks for the token usage report or document, asks where tokens are going or how many tokens the workflow saves, runs /token-usage, or when a sprint ends and its PRs are merged.
---

# Token usage

Turns the log written by the `token-track` hook into the document the team reviews in [governance](../../docs/governance.md). Token tracking is on by default; see [harness configuration](../../docs/development-environment/practices/harness-configuration.md).

## Steps

1. **Check the log.** Read `artefacts/token-log.jsonl` in the project. If it is missing or empty, say that token tracking has recorded nothing (it may be turned off under `token-tracking` in `artefacts/harness-preferences.md`) and stop.
2. **Pick the period.** Use the dates the user names. At the end of a sprint, use the sprint's start date. Otherwise use the whole log.
3. **Get the numbers.** Run `.claude/hooks/workflow-hook.sh token-report <YYYY-MM-DD> </dev/null` (omit the date for the whole log; in the workflow repo itself the script is `hooks/workflow-hook.sh`). It prints the totals, the tables by request category and by practice, the biggest prompts and the estimated savings. Do not recompute them by hand.
4. **Write the document** to `artefacts/token-usage.md`, replacing any earlier one, with the heading `# Token usage`, the period and today's date, then the script's output unchanged, then a short `## What stands out` section of three to five lines: the category or practice taking the most tokens, any prompt far larger than the rest, and where a practice should be adjusted. Add a `## How to read this` section stating the definitions below, so the meeting does not misread the savings.
5. **Report** the headline numbers and the file path. The file is tracked in git so the team can see it; do not commit it on your own. At the end of a sprint, mention it next to the Agent ROI page; do not write it to Confluence unless the user asks.

## Definitions to put in the document

- **Tokens used** is input, output and cache-write tokens for the agent's work on a prompt, including its tool calls. Tokens read from cache are shown separately because Claude Code re-reads the same context on every step.
- **Category** is chosen by keywords in the prompt (git, review, bug, refactor, docs, feature, question, other), so it is approximate.
- **Practice** is tagged from what the agent did on the prompt: verification loop (tests, linting, type checks, the `code-reviewer`), context engineering (CodeGraph, project memory, `/compact`), harness configuration (subagents, teams, settings, `/workflow-configure`) and prompt engineering (a refined prompt was offered). A prompt can touch several practices. A tag marks where the tokens were spent, not a split of them.
- **Estimated saved** counts uses of a tool multiplied by an assumed saving per use. The assumption is `codegraph-tokens-saved-per-call` in `artefacts/token-baselines.md` (6,000 if the file is missing), written as `- codegraph-tokens-saved-per-call: 6000`. It is an estimate to calibrate in governance, not a measurement: the tokens the agent would have spent without the tool cannot be observed.
- Tokens spent by subagents and teammates run in their own sessions and are not in this log.

## Limits to tell the user

The log is per person and per machine, like `artefacts/harness-preferences.md`, and is git-ignored because it holds prompt topics. For a team-wide document, teammates share their `token-log.jsonl` files and the combined lines are placed in one file before running the report.
