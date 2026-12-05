# Design history

These documents record how claude-box was designed: the ideas, requirements and plans
behind it, and the experiments that tested them. **You don't need any of them to use the
tool**; start with the [README](../README.md). Each document reflects its own date, so the
code may have moved on since.

The layout follows the conventions of the
[compound-engineering](https://github.com/EveryInc/compound-engineering-plugin) plugin,
whose ideate, brainstorm and plan skills write dated files to `ideation/`, `brainstorms/`
and `plans/`, look for earlier documents there, and link them through `origin:` fields. Keep
the files where they are, so those lookups and links keep working.

Titles, dates, types and statuses come from each file's frontmatter. Where it doesn't
record one, the title is the file's first heading, the date comes from the file name or the
heading, and the type from the folder. A dash means no status is recorded.

## Sandboxed autonomous Claude Code in Docker (June 2026)

The original design, on the same topic as the June ideation below. Its core shipped: the
launcher, the egress firewall, the plugin seed and the issue loop. Some of its acceptance
criteria were never built: cost and duration caps enforced by the orchestrator, redaction
of GitHub tokens in logs, a soft cap on subagents below the container's limits, and the
`docs/solutions/` notes on verified gotchas.

| Date | Title | Type | Status |
|---|---|---|---|
| 2026-06-08 | [Sandboxed "Unrestricted" Claude Code in Docker](brainstorms/2026-06-08-sandboxed-claude-docker-requirements.md) | Requirements | — |
| 2026-06-08 | [Sandboxed Autonomous Claude Code in Docker (claude-box)](plans/2026-06-08-001-feat-sandboxed-autonomous-claude-docker-plan.md) | Plan (feat) | active |

## Seal the image (October 2026)

Grew out of idea 1 of the October ideation below.

| Date | Title | Type | Status |
|---|---|---|---|
| 2026-10-05 | [Seal the Image: policy that outranks anything a session writes or reaches](brainstorms/2026-10-05-seal-the-image-requirements.md) | Requirements | — |
| 2026-10-05 | [feat: Seal the image — policy that outranks anything a session writes or reaches](plans/2026-10-05-001-feat-seal-the-image-plan.md) | Plan (feat) | active |
| 2026-10-05 | [Deepening log — "Seal the image" plan](plans/2026-10-05-001-feat-seal-the-image-plan-deepening-log.md) | Deepening log | — |
| 2026-10-05 | [Prototypes for the "Seal the image" plan](plans/2026-10-05-001-seal-the-image-prototypes/README.md) | Prototypes | — |
| 2026-10-01 | [claude-box — grounding summary for ideation (2026-10-01)](plans/2026-10-05-001-seal-the-image-prototypes/research/grounding.md) | Research | — |

The rest of the prototypes folder holds the prototype scripts, filters and config drafts
themselves, in subfolders by area. Two of its files are notes rather than prototypes:
`network/engine-27-notes.md`, links to the Docker source behind the `# ExtServers:` forms, and
`npm/claude-md-npm.md`, a draft "Package install scripts" section for the agent's
`CLAUDE.md`.

## Ideation

Ranked lists of ideas, kept apart from the topics above because each one ranges over the
whole project.

| Date | Title | Type | Status |
|---|---|---|---|
| 2026-06-06 | [Ideation: Sandboxed "Unrestricted" Claude Code in Docker](ideation/2026-06-06-sandboxed-claude-ideation.md) | Ideation | — |
| 2026-10-01 | [Ideation: Evals, Guardrails and Cost Controls for claude-box](ideation/2026-10-01-evals-guardrails-cost-controls-ideation.md) | Ideation | — |
| 2026-11-06 | [Ideation: Modern AI-Coding Practices for claude-box](ideation/2026-11-06-modern-ai-coding-practices-ideation.md) | Ideation | — |
