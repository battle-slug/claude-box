# Prototypes for the "Seal the image" plan

Research artefacts for [`../2026-10-05-001-feat-seal-the-image-plan.md`](../2026-10-05-001-feat-seal-the-image-plan.md), added on 2026-10-05 so the plan's references stay in the repo.

**These are prototypes, not the implementation.** None of them is wired into the image, the launcher or the loop. Each was written to answer one planning question against Claude Code 2.1.221 (logged out, on macOS, no Docker daemon). The plan's phases say what each one still needs before it is promoted. Files are stored non-executable on purpose.

| Folder / file | What it is | Promoted in | Known gaps before promotion |
|---|---|---|---|
| `merge-gate/merge-gate.v2.sh` | Managed PreToolUse hook for the Bash tool (R5b). **Authoritative starting point.** | Phase 2 → `docker/hooks/merge-gate.sh` | No timeout or control-path git overrides yet; reads the default branch from `origin/HEAD` only (plan D30 adds the root-resolved name and the union); no `bash -p` / `GIT_*` scrub; spawns `jq` three times per call |
| `merge-gate/matrix.v2.sh`, `matrix-additions.sh` | Command matrix for the hook (76 rows + 28 additions), headless and interactive | Phase 2 → `docker/hooks/merge-gate-test.sh` | Takes `<cwd> <branch>` positionally; must build its own fixtures; needs the FIFO `include.path` stall fixture and a `--quick` mode |
| `merge-gate/merge-gate.v1.sh`, `matrix.v1.sh` | First version of the hook and its 76-row matrix (green) | — | Kept for comparison only |
| `merge-gate/timeout-shim` | Host stand-in for coreutils `timeout` (macOS has no `/usr/bin/timeout`) | Phase 2 host check | Test-only; never ships in the image |
| `merge-gate/denial-reasons.json` | Sample of how a hook denial appears in the stream | Phase 5 / 6 reference | — |
| `headless/build-repo-context.sh` | Builds the appended system-prompt file from a repository's `CLAUDE.md` and rules (R11) | Phase 5 → `docker/bin/cb-build-context` | Signature and write are not the planned ones (`<role-prompt> <repo> <out>`, temp + `mv`); follows a symlinked `CLAUDE.md`; header wording claims the text "overrides" |
| `headless/call.sh`, `summarise.sh` | Draft of the headless call and of the result summary | Phase 5 → `docker/bin/cb-headless`, `orchestrator/loop.sh` | Written before the single-wrapper decision (plan D29) |
| `headless/stub-claude` | Stub `claude` that replays a stream-json file and exits 1 | Phase 5 → `docker/loop-test.sh` | Needs `STUB_STREAM`; pair it with `loop-sim/` |
| `probe/seal-probe.sh` | First draft of the seal probe (R16) | Phase 6 → `docker/seal-probe.sh` | Probe ids differ from the frozen table in the plan; passes `--append-system-prompt` together with the file form; still asserts `sudo -n`; calls programs by bare name; runs the model probes from the hostile fixture |
| `probe/classify.sh` | Result-classification snippets for model-driven probes | Phase 6 | — |
| `loop-sim/{gh,claude,cb-ensure-labels,gh-kill-wrapper}` | Stubs used to exercise `orchestrator/loop.sh` without GitHub or a model | Phase 5 → `docker/loop-test.sh` | The `claude` stub prints plain text (use `headless/stub-claude`); there is no driver script yet |
| `plugins/assert.sh`, `managed/seed-check.jq` | Seed ↔ managed-policy agreement check (plugin id and marketplace source) | Phase 1 build assertion, boot self-check | — |
| `plugins/seed-version-assert.sh` | Logs the seeded plugin version and fails if it ships hooks | Phase 1 build assertion | — |
| `plugins/rewrite.sh` | Agent-stage rewrite of the plugin record files from the seed | Phase 3 → `docker/agent-stage.sh` | — |
| `network/extservers-parse.sh` + `*.conf` | Parser for Docker's `# ExtServers:` line, with Engine 27 / 28 / default-bridge fixtures | Phase 1 → `docker/init-firewall.sh`, `docker/firewall-parse-test.sh` | — |
| `network/engine-27-notes.md` | Links to the moby source that writes the `# ExtServers:` line, per engine version | Reference | — |
| `settings/agent-stage-settings.sh`, `carry.jq`, `policydiff.jq` | Remove/migrate sets and the settings rewrite (preference carry-forward, policy diff) | Phase 3 → `docker/agent-stage.sh`, `docker/settings-rewrite-test.sh` | Written before the operand-order and one-directional-diff corrections in the plan — follow the plan, not these files, where they differ |
| `managed/managed-settings.draft.json` | Managed policy validated on the 2.1.221 binary | Phase 2 → `agent/managed-settings.json` | Superseded by the JSON in the plan (absolute anchors, extra rules, hook entry) |
| `managed/keys-check.jq`, `denials.jq` | Exact-key-set assertion for the managed file; denied-command extraction from a stream | Phase 1 build assertion; Phase 5 | — |
| `etc/tmux.conf`, `etc/gitconfig`, `etc/envw.sh` | Proposed image config files and a POSIX-quoting env writer | Phase 1 → `docker/etc/` | — |
| `launcher/snippets.sh` | bash 3.2 helpers for the launcher with a no-daemon test harness | Phase 4 → `bin/claude-box`, `docker/launcher-test.sh` | — |
| `root-stage/*.sh` | Root-stage environment, exec line, build assertions, label check | Phase 1 → `docker/entrypoint.sh`, `docker/assert-image.sh` | Written before the entrypoint split (plan D26) |
| `npm/*` | npm / pnpm install-script experiments and the managed-`CLAUDE.md` npm paragraph | Phase 1, Phase 2 | — |

| `research/grounding.md` | The verified-defects file the plan's Problem Statement cites (C1–C8, G1–G11, E1–E7, X1–X11), written during the repo assessment | Reference | Predates the plan; where the two differ, the plan is right |

Not copied: strings dumps of the Claude Code binaries, downloaded documentation and moby sources (large, reproducible), and the planning research digest (large, partly superseded — its verified results are in the plan; what changed during deepening is in [`../2026-10-05-001-feat-seal-the-image-plan-deepening-log.md`](../2026-10-05-001-feat-seal-the-image-plan-deepening-log.md)).
