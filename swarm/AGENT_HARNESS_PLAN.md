# Swarm research harness plan

**Status** — Proposed implementation sequence. The commands below describe the intended interface.

The first milestone is a fresh agent conversation that can answer “Review the last three experiments, investigate any regressions, and recommend the next run” without a manual export. The next milestone is launching and monitoring a bounded experiment that survives the conversation ending.

## Architecture

Use a persistent local Node process to own a dedicated headless browser profile. The browser joins the existing WebRTC swarm as a control peer. Short-lived CLI invocations talk to the process over a user-only local socket. A later MCP adapter calls the same operations. Disconnecting a client leaves the session running.

- Keep OTP, WebRTC, IndexedDB, blob retrieval, and signing in the browser. Leave local rollout workers off by default. Reuse [the session](ui/src/session.js) through a narrow adapter that accepts named operations and returns plain data. Avoid DOM scraping and exposing arbitrary browser evaluation.
- Keep process supervision, request validation, output formatting, budgets, and the research journal in Node. Use [the Chrome test helper](web/chrome.mjs) as a reference for browser startup, with a persistent profile and explicit shutdown for the daemon.
- Use existing [exports](ui/src/experiment_export.js), [paired comparisons](ui/src/evaluation_pairs.js), and [launch validation](ui/src/experiment_launch.js). Share calculations with the UI. Keep the simulator, training implementation, wire protocol, and signaling service unchanged in the first milestone.
- Treat the local agent and daemon as operating under the same OS user. A restricted tool interface limits mistakes but cannot isolate secrets from an agent with unrestricted access to the same files. Revisit process isolation or delegated signing before supporting untrusted clients.

## 1. Observe and compare

**Proposed CLI**

```sh
spire swarm status --json
spire experiments list --limit 3 --json
spire experiments show SERIES --json
spire rounds compare SERIES 10 20 --json
```

1. Build a local fixture using the relay and signed records from [the paired report test](web/paired_report_test.mjs). Join from a separate profile pinned to the expected room, admin public key, and engine version. Verify private-room admission with a valid invite and failure on expiry. Never generate a replacement admin identity on a failed join.
2. Prove the observer cannot sign, advance training, reissue chunks, start compute, or publish lifecycle changes. A normal admin session can advance automatically even with rollout workers off. A contributor session restricts analytics and can auto-start compute. Test the non-signing control path explicitly. If needed, separate admission from worker startup in the session adapter while preserving contributor restrictions.
3. Add daemon start, status, reconnect, and stop. Prevent duplicate ownership of a profile. Return bounded, versioned JSON with observation time, room, public key, engine version, connection state, and result coverage. Distinguish disconnected cached data, partial synchronization, and an empty result. Keep diagnostics off JSON stdout and credentials out of logs.
4. List distinct series by latest activity and show per-round progress, model revisions, training summaries, and held-out results separately. Compare only compatible completed evaluations within a series. Include matched counts, truncation counts, paired floor differences, and uncertainty. Fetch individual rows on demand.

**Exit check** — Reproduce the UI's paired JSON statistics from a second peer. Restart the daemon, read cached results offline, reconnect, and observe a newly completed round. Verify no signing or compute occurred. Give the agent only CLI access and check that it can produce the first review with series and round references.

## 2. Launch and monitor bounded experiments

- Add preview, launch, extend, pause, resume, and wait-for-round operations. Preview the resolved configuration, parent checkpoint, seed ranges, evaluation schedule, and planned workload without publishing. Revalidate against current state before signing.
- Decide which session owns automatic training and round advancement before enabling writes. Start with one designated admin controller. Test coexistence with the dashboard and recovery after the controller exits. If ownership cannot be guaranteed, route commands through the existing controller before enabling a second signer.
- Default to observation. Enable writes for explicitly authorized series and budgets. Bound rounds, runs, simulations, and concurrent series. Account for evaluation work and extensions. Distinguish enforceable workload limits from estimated elapsed time. A disconnected controller cannot guarantee a wall-clock stop.
- Persist a request ID and intended series ID before publication. Reconcile uncertain outcomes against the replica before retrying. Return the published IDs or a specific failure. Keep key export, invitations, cache clearing, cancellation, and reserved final comparisons outside the initial tool set.
- Report pending, completed, stalled, disconnected, and timed-out waits with the last observed progress. A client timeout leaves the experiment running.

**Exit check** — Launch a tiny series on a local test swarm, disconnect the CLI, restart the controller, and verify one series advances through training and evaluation. Retry the same launch without duplicating it. Exercise pause, resume, extension, invalid seeds, and rejected over-budget requests.

## 3. Investigate behavior and replays

- Expose [training behavior](ui/src/training_behavior.js) by series, round range, and character. Use the existing analytics rollups for card, relic, encounter, and run-ending summaries.
- Support seed-level inspection and [paired replay analysis](ui/src/paired_replays.js). Start with the largest paired floor changes, retrieve recordings on demand, and return compact decision windows with run and cursor references.
- Report requested, available, and successfully analyzed pairs, qualifying opportunities, occurrences, and distinct affected seeds. Preserve aggregate comparisons when recordings expire. Treat choices after divergence as descriptive evidence.

**Exit check** — Match the UI on a known paired fixture. Remove one recording and verify the report identifies missing evidence without changing the aggregate comparison.

## 4. Preserve research history

Store a local investigation record with the hypothesis, controls, primary metric, budget, linked series, configuration, code and engine revisions, observations, conclusion, and next question. Start with structured files. Archive selected reports and evidence alongside the record before replay pruning or an engine upgrade. Keep archived evidence outside live replica storage.

**Exit check** — From a fresh conversation, recover why a run happened and reproduce its reported comparison after the live cache is gone. Label unavailable replay evidence and prevent archived records from entering a new engine scope.

## 5. Add MCP and optional unattended operation

Expose the tested operations through a thin MCP adapter. Keep permission checks and budgets in the shared service. Let the daemon track progress and persist completion, stall, and budget events. Invoke an agent only when an event requires interpretation. Start with interactive recommendations and make unattended follow-up launches an explicit opt-in.

**Exit check** — Verify CLI and MCP return equivalent evidence and enforce identical limits. Restart during a wait and confirm a completion event produces one follow-up decision without a duplicate launch.

## Verification and delivery

Deliver each behavior with focused tests in a small commit. Use a local relay, disposable test credentials, and isolated browser profiles for integration tests. Follow [swarm verification](README.md#verification) for affected packages. Add real CLI usage and recovery instructions to the README as commands ship.

Defer a native peer, remote hosting, new protocol roles, and a cloud archive until a concrete workflow requires them.
