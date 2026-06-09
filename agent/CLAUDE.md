# claude-box — Agent Operating Model

This sandbox runs Claude Code autonomously against **one GitHub repository**, using that
repo's **Issues** as both the planning surface and the work queue. The container is the
safety boundary (no host files, default-deny egress, non-root, resource limits), so Claude
operates with permissions bypassed *inside* it.

There are two prompt-selected modes:

## Planning / debugging mode  (`claude-box plan`)
Turn a goal or bug into small, well-scoped GitHub issues labeled **`agent:draft`**, with
`Depends-on: #N` lines for ordering — then stop. No implementation. A human reviews the
drafts and promotes the ones to do by relabeling them **`agent:ready`**.
See `prompts/planning.md`.

## Autonomous execution mode  (`claude-box run`, Phase 5)
Work the **`agent:ready`** queue to completion. Per issue: branch `work/issue-<N>` off
`agent/integration` → implement → tests green → comment progress → open a PR targeting the
default branch (human merges) → merge into `agent/integration` so dependents build on it →
close the issue. Issues that can't be finished get **`agent:blocked`** + a comment, and the
loop moves on.

## Label convention
| Label | Meaning | Set by |
|-------|---------|--------|
| `agent:draft`   | Proposed by planning mode; awaiting triage | agent (planning) |
| `agent:ready`   | Admitted to the autonomous queue | **human** (triage gate) |
| `agent:blocked` | Couldn't be completed; needs a human | agent (execution) |

## Human gates
- Promotion `agent:draft` → `agent:ready` is always a human action.
- Merging a PR to the default branch is always a human action. The agent only opens PRs and
  stacks work on `agent/integration`.
