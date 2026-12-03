# Governance

**Frequency:** every 2 weeks.

## Artefacts

- Existing skeleton templates/boilerplate repos for bootstrapping
- Global company engineering standards and guidelines

## What we review

During governance meetings we review:

- The time saved, from the agent's evaluation of ticket velocity ([Agent ROI](development-environment/README.md))
- Where tokens go, and how many the workflow saves: the [token usage](development-environment/README.md) document (`artefacts/token-usage.md`), generated from token tracking on request and at the end of a sprint. It shows tokens by request category and by practice, the biggest prompts, and an estimated saving against working without the tools. The saving is an estimate built on assumed per-use figures that governance calibrates in `artefacts/token-baselines.md`
- The practices: [prompt/context engineering, harness configuration and verification loops](development-environment/practices/README.md)

Based on what the review shows, we adjust those practices accordingly, for example when one practice takes a large share of the tokens for little benefit.

## What governance maintains

- Code quality
- Collaboration
- Architecture (guards against drift)
