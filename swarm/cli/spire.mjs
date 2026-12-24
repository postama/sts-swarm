import { spawn } from "node:child_process";
import { randomUUID } from "node:crypto";
import { chmod, mkdir, readFile, unlink, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { launchObserverChrome } from "./chrome_pipe.mjs";
import {
  DAEMON_SCHEMA_VERSION,
  loadConfigFile,
  profileLockPath,
  readAdminKeyFile,
  readInviteFile,
  resolveStateDir,
  SpireError,
  statePaths,
} from "./config.mjs";
import { validateRequestId } from "./controller_store.mjs";
import { probeDaemonSocket, sendIpcRequest } from "./ipc.mjs";
import { loadLaunchConfigFile } from "./launch_config.mjs";
import { acquireLock, cleanupStaleState, isPidAlive, isSpireDaemonPid, readLockFile } from "./lock.mjs";
import { runMcpStdioServer } from "./mcp_server.mjs";
import {
  captureAnalyzeEvidence,
  captureBehaviorEvidence,
  captureCompareEvidence,
  captureReplayEvidence,
  reproduceComparisonOffline,
} from "./research_capture.mjs";
import {
  createInvestigation,
  listInvestigations,
  MAX_LIST_INVESTIGATIONS,
  readEvidence,
  readInvestigation,
  readJsonInputFile,
  resolveArchiveDir,
  updateInvestigation,
} from "./research_store.mjs";
import { DEFAULT_STALL_WINDOW_MS, waitForRound } from "./round_wait.mjs";
import { buildErrorResponse, buildStoppedStatus } from "./status.mjs";
import {
  MAX_EVENT_LIST_LIMIT,
  MAX_WATCH_LIST_LIMIT,
  MAX_WATCH_POLL_INTERVAL_MS,
  MAX_WATCH_TIMEOUT_MS,
  MIN_WATCH_POLL_INTERVAL_MS,
  MIN_WATCH_TIMEOUT_MS,
  VALID_DECISION_ACTIONS,
  VALID_EVENT_KINDS,
  VALID_EVENT_STATUSES,
  VALID_WATCH_MODES,
  VALID_WATCH_STATUSES,
} from "./watch_store.mjs";
import {
  DEFAULT_BEHAVIOR_TIMEOUT_MS,
  MAX_BEHAVIOR_ROUND_SPAN,
  MAX_BEHAVIOR_TABLE_LIMIT,
  MAX_BEHAVIOR_TIMEOUT_MS,
  VALID_BEHAVIOR_CHARACTERS,
} from "../ui/src/behavior_report.js";
import {
  DEFAULT_ANALYZE_TIMEOUT_MS,
  DEFAULT_REPLAY_TIMEOUT_MS,
  MAX_ANALYZE_EXAMPLE_LIMIT,
  MAX_ANALYZE_FINDING_LIMIT,
  MAX_ANALYZE_LIMIT,
  MAX_ANALYZE_OPPORTUNITY_LIMIT,
  MAX_ANALYZE_SEEDS,
  MAX_ANALYZE_TIMEOUT_MS,
  MAX_REPLAY_TIMEOUT_MS,
  MAX_REPLAY_WINDOW_SIZE,
  VALID_REPLAY_CHARACTERS,
  VALID_REPLAY_PHASES,
} from "../ui/src/replay_report.js";

const DAEMON_SCRIPT = join(import.meta.dirname, "daemon.mjs");

const USAGE = [
  "Usage:",
  "  spire swarm <start --config PATH | provision-controller --config PATH --key-file PATH | status | reconnect | stop> [--state-dir PATH] [--chrome PATH] [--json]",
  "  spire experiments list [--limit N] [--state-dir PATH] [--json]",
  "  spire experiments show <SERIES> [--limit N] [--before-round R] [--state-dir PATH] [--json]",
  "  spire experiments behavior <SERIES> [--from-round FIRST] [--to-round LAST] [--character CHAR] [--min-offers N] [--table-limit N] [--timeout-ms MS] [--state-dir PATH] [--json]",
  "  spire experiments preview --config PATH [--schedule-limit N] [--state-dir PATH] [--json]",
  "  spire experiments launch --config PATH --request-id ID [--state-dir PATH] [--json]",
  "  spire experiments extend <SERIES> --rounds N --request-id ID [--state-dir PATH] [--json]",
  "  spire experiments pause <SERIES> --request-id ID [--state-dir PATH] [--json]",
  "  spire experiments resume <SERIES> --request-id ID [--state-dir PATH] [--json]",
  "  spire rounds compare <SERIES> <BASELINE_ROUND> <COMPARISON_ROUND> [--seed SEED] [--state-dir PATH] [--json]",
  "  spire rounds replay <SERIES> <ROUND> --seed SEED [--phase eval|train] [--cursor N] [--window-size N] [--timeout-ms MS] [--state-dir PATH] [--json]",
  "  spire rounds analyze <SERIES> <BASELINE_ROUND> <COMPARISON_ROUND> [--limit N] [--character CHAR] [--seed SEED ...] [--example-limit N] [--finding-id ID] [--example-offset N] [--finding-limit N] [--finding-offset N] [--opportunity-limit N] [--opportunity-offset N] [--timeout-ms MS] [--state-dir PATH] [--json]",
  "  spire rounds wait <SERIES> <ROUND> --timeout-ms N [--stall-ms M] [--state-dir PATH] [--json]",
  "  spire research create [--input PATH] [--id ID] [--title TEXT] [--hypothesis TEXT] [--controls TEXT] [--primary-metric TEXT] [--status STATUS] [--engine-version HEX] [--code-revision SHA] [--observation TEXT] [--conclusion TEXT] [--next-question TEXT] [--archive-dir PATH] [--json]",
  "  spire research update <ID> [--input PATH] [--title TEXT] [--hypothesis TEXT] [--controls TEXT] [--primary-metric TEXT] [--status STATUS] [--engine-version HEX] [--code-revision SHA] [--observation TEXT] [--conclusion TEXT] [--next-question TEXT] [--archive-dir PATH] [--json]",
  "  spire research list [--limit N] [--status STATUS] [--archive-dir PATH] [--json]",
  "  spire research show <ID> [--evidence-id EID] [--archive-dir PATH] [--json]",
  "  spire research capture <ID> <compare|behavior|replay|analyze> ... [--label TEXT] [--expected-engine-version HEX] [--expected-room ROOM] [--expected-admin HEX] [--state-dir PATH] [--archive-dir PATH] [--json]",
  "  spire research reproduce <ID> [--evidence-id EID] [--archive-dir PATH] [--json]",
  "  spire watches create <SERIES> <ROUND> [--watch-id ID] [--poll-interval-ms MS] [--timeout-ms MS] [--stall-ms MS] [--mode interactive|unattended] [--unattended-opt-in] [--budget-file PATH] [--label TEXT] [--state-dir PATH] [--json]",
  "  spire watches list [--status STATUS] [--series-id SERIES] [--limit N] [--state-dir PATH] [--json]",
  "  spire watches show <WATCH_ID> [--state-dir PATH] [--json]",
  "  spire watches cancel <WATCH_ID> [--reason TEXT] [--state-dir PATH] [--json]",
  "  spire events list [--watch-id ID] [--status STATUS] [--kind KIND] [--actionable-only] [--pending-only] [--limit N] [--state-dir PATH] [--json]",
  "  spire events decide <EVENT_ID> --action recommend|acknowledge|dismiss|launch [--watch-id ID] [--summary TEXT] [--input PATH] [--config PATH] [--consumer-id ID] [--state-dir PATH] [--json]",
  "  spire mcp serve [--state-dir PATH] [--archive-dir PATH] [--enable-controller]",
].join("\n");

function parseStrictInt(raw, name, { min = 0, max = Number.MAX_SAFE_INTEGER } = {}) {
  if (typeof raw !== "string" || !/^\d+$/.test(raw.trim())) {
    throw new SpireError("BAD_ARGS", `${name} must be an integer.`);
  }
  const value = Number(raw.trim());
  if (!Number.isSafeInteger(value) || value < min || value > max) {
    throw new SpireError("BAD_ARGS", `${name} must be an integer between ${min} and ${max}.`);
  }
  return value;
}

function formatHumanReport(commandKey, payload) {
  if (commandKey === "experiments.list") {
    const lines = [
      `State: ${payload.state} | Series: ${payload.returned}/${payload.totalSeries} (limit ${payload.limit})`,
    ];
    if (!payload.series?.length) {
      lines.push("No observed experiments.");
      return lines.join("\n");
    }
    for (const s of payload.series) {
      const evalText = s.latestEvaluation
        ? `R${s.latestEvaluation.round} mean=${s.latestEvaluation.meanFloors?.toFixed(2) ?? "—"} win=${s.latestEvaluation.winPercent?.toFixed(1) ?? "—"}%`
        : "none";
      lines.push(
        `- ${s.seriesId} (${s.label}) | status=${s.status} | rounds=${s.progress.roundsObserved}/${s.progress.roundsPlanned ?? "?"} | latestEval=${evalText}`,
      );
    }
    return lines.join("\n");
  }
  if (commandKey === "experiments.show") {
    const lines = [
      `Series: ${payload.seriesId} (${payload.label}) | state=${payload.state} | status=${payload.status}`,
      `Rounds: observed=${payload.roundsSummary.observedCount} planned=${payload.roundsSummary.planned ?? "?"} missing=${payload.roundsSummary.missingRoundCount} | showing=${payload.pagination.returned} (hasMore=${payload.pagination.hasMore}${payload.pagination.nextBeforeRound ? `, nextBeforeRound=${payload.pagination.nextBeforeRound}` : ""})`,
    ];
    if (payload.eligibleBaseline) {
      lines.push(
        `Eligible baseline pair: R${payload.eligibleBaseline.baselineRound} -> R${payload.eligibleBaseline.comparisonRound}`,
      );
    }
    if (payload.finalPanel?.reserved) {
      lines.push("Final panel: reserved (separate from development evaluations)");
    }
    for (const r of payload.rounds ?? []) {
      const trainText = r.train
        ? `train=${r.train.chunksObserved}/${r.train.chunksExpected} (${r.train.status})`
        : "train=missing";
      const evalText = r.evaluation?.present
        ? `eval=${r.evaluation.chunksObserved}/${r.evaluation.chunksExpected} (${r.evaluation.status}, mean=${r.evaluation.summary.meanFloors?.toFixed(2) ?? "—"})`
        : `eval=${r.evaluation?.status ?? "missing"}`;
      lines.push(`  R${r.round}: ${trainText} | ${evalText}`);
    }
    return lines.join("\n");
  }
  if (commandKey === "experiments.behavior") {
    const cov = payload.behaviorCoverage;
    const rf = cov.rollupFetch;
    const lines = [
      `Behavior ${payload.seriesId} (${payload.label ?? "unlabeled"}) | state=${payload.state} | char=${payload.character} | rounds=${payload.filters.fromRound}..${payload.filters.toRound}`,
      `Coverage: loadedRollups=${cov.loadedRollupRoundCount}/${cov.requestedRoundCount} (digests ${rf.digestsLoaded}/${rf.uniqueDigestsRequested}, unavailable=${rf.digestsUnavailable}, invalid=${rf.digestsInvalid}) | missingManifest=${cov.missingManifestRounds.length} missingTraining=${cov.missingTrainingReportRounds.length} partialResults=${cov.partialResultRounds.length}`,
      `Mix: runs=${payload.mix.runs} meanFloors=${payload.mix.meanFloors?.toFixed(2) ?? "—"} win=${payload.mix.winRate != null ? `${(payload.mix.winRate * 100).toFixed(1)}%` : "—"}`,
      `Tables: cards=${payload.tables.cards.returned}/${payload.tables.cards.totalRows} relics=${payload.tables.relics.returned}/${payload.tables.relics.totalRows} runEnders=${payload.tables.runEnders.returned}/${payload.tables.runEnders.totalRows} (losses=${payload.tables.runEnders.losses ?? "incomplete"})`,
    ];
    return lines.join("\n");
  }
  if (commandKey === "rounds.compare") {
    const ci = payload.overall?.confidenceInterval;
    const ciText = ci?.available ? `[${ci.lower.toFixed(2)}, ${ci.upper.toFixed(2)}]` : "unavailable";
    const lines = [
      `Compare ${payload.seriesId}: R${payload.baseline.round} -> R${payload.comparison.round} (comparison - baseline, ${payload.panel})`,
      `Pairs: ${payload.overall.pairs} | Mean floors: ${payload.overall.baselineMeanFloors?.toFixed(2) ?? "—"} -> ${payload.overall.comparisonMeanFloors?.toFixed(2) ?? "—"} | Delta: ${payload.overall.meanDelta?.toFixed(2) ?? "—"} | 95% CI: ${ciText}`,
      `Caps: baseline=${payload.overall.caps.baseline} comparison=${payload.overall.caps.comparison} either=${payload.overall.caps.either}`,
    ];
    if (payload.seedLookup) {
      if (payload.seedLookup.matched) {
        const row = payload.seedLookup.row;
        lines.push(
          `Seed ${row.seed} (${row.character}): baseline=${row.baseline.floors}${row.baseline.capped ? " (capped)" : ""} -> comparison=${row.comparison.floors}${row.comparison.capped ? " (capped)" : ""} | delta=${row.delta}`,
        );
      } else {
        lines.push(`Seed ${payload.seedLookup.requestedSeed}: ${payload.seedLookup.message}`);
      }
    }
    return lines.join("\n");
  }
  if (commandKey === "experiments.preview") {
    const p = payload.preview;
    const r = p.resolved;
    const w = p.workload;
    const s = p.schedule;
    const arch = `${r.architecture.width}x${r.architecture.layers}x${r.architecture.heads}`;
    const startDesc = r.launchMode === "fresh"
      ? `fresh (initSeed=${r.initSeed}, optimizer=${r.optimizerState})`
      : `resume (${p.checkpoint.source} -> ${p.checkpoint.revision.slice(0, 12)}, optimizer=${r.optimizerState})`;
    const lines = [
      `Preview (unpublished, read-only) | state=${payload.state} | room=${payload.scope?.room ?? "?"}`,
      `Mode: ${startDesc} | char=${r.character} A${r.ascension} | arch=${arch} lr=${r.learningRate} sims=${r.simulations}`,
      `Workload: ${w.trainingRuns} train + ${w.heldOutRuns} held-out = ${w.totalRuns} total runs (${w.rounds} rounds x ${w.runsPerRound} train / ${w.evalRunsPerRound} eval)`,
      `Seeds: train=${s.trainingRange.start}..${s.trainingRange.end} | eval=${s.heldOutRange ? `${s.heldOutRange.start}..${s.heldOutRange.end} (${s.heldOutReuse})` : "disabled"} | coverage=${p.seedCoverage.status}`,
    ];
    if (p.warnings?.length) {
      lines.push(`Warnings: ${p.warnings.map((wItem) => wItem.code).join(", ")}`);
    }
    return lines.join("\n");
  }
  if (commandKey === "experiments.launch") {
    const l = payload.launch;
    const remote = l.remoteReceipt
      ? `broadcast=${l.remoteReceipt.broadcastAttempted} readyPeers=${l.remoteReceipt.readyPeerCount}`
      : "broadcast=false";
    return [
      `Launched ${l.seriesId} (manifest=${l.manifestId}, requestId=${l.requestId}${l.idempotentReplay ? ", replay" : ""})`,
      `Model: ${l.modelRevision?.slice(0, 12) ?? "—"} | durableLocal=${l.durableLocal} | ${remote}`,
      `Reservation: ${l.reservation.rounds} rounds x (${l.reservation.runsPerRound} train + ${l.reservation.evalRuns} eval) = ${l.reservation.totalRuns} planned runs`,
    ].join("\n");
  }
  if (commandKey === "experiments.extend") {
    const e = payload.extension;
    const remote = e.remoteReceipt
      ? `broadcast=${e.remoteReceipt.broadcastAttempted} readyPeers=${e.remoteReceipt.readyPeerCount}`
      : "broadcast=false";
    return [
      `Extended ${e.seriesId} -> ${e.manifestId} (+${e.addedWorkload.rounds} rounds, total=${e.totalWorkload.rounds}, requestId=${e.requestId}${e.idempotentReplay ? ", replay" : ""})`,
      `Parent: R${e.parentRound} (${e.parentModelRevision?.slice(0, 12) ?? "—"}) | durableLocal=${e.durableLocal} | ${remote}`,
      `Workload: +${e.addedWorkload.totalRuns} runs (total=${e.totalWorkload.totalRuns} planned runs)`,
    ].join("\n");
  }
  if (commandKey === "experiments.pause" || commandKey === "experiments.resume") {
    const lc = payload.lifecycle;
    const verb = commandKey === "experiments.pause" ? "Paused" : "Resumed";
    const targets = (lc.targets ?? []).map((t) => `${t.manifestId}@r${t.revision}`).join(", ") || "series hold only";
    return [
      `${verb} ${lc.seriesId} (requestId=${lc.requestId}${lc.idempotentReplay ? ", replay" : ""}) | state=${lc.state}`,
      `Targets: ${targets}`,
    ].join("\n");
  }
  if (commandKey === "rounds.wait") {
    const w = payload.wait;
    const p = w.progress;
    const trainText = p?.train?.present
      ? `${p.train.chunksObserved}/${p.train.chunksExpected} (${p.train.status})`
      : "missing";
    const evalText = p?.evaluation?.scheduled === false
      ? "disabled"
      : (p?.evaluation?.present ? `${p.evaluation.chunksObserved}/${p.evaluation.chunksExpected} (${p.evaluation.status})` : "pending");
    return [
      `Round wait ${w.seriesId} R${w.round}: ${w.status}${w.cachedOffline ? " [cached_offline]" : ""} (${w.elapsedMs}ms)`,
      `Train: ${trainText} | Eval: ${evalText} | Reason: ${w.reason}`,
    ].join("\n");
  }
  if (commandKey === "rounds.replay") {
    const lines = [
      `Replay ${payload.seriesId} R${payload.round} (${payload.phase}) seed=${payload.seed} (${payload.character}) | outcome=${payload.outcome} floors=${payload.floors}${payload.capped ? " (capped)" : ""} | evidence=${payload.evidenceStatus}`,
    ];
    if (payload.window) {
      const w = payload.window;
      lines.push(
        `Window: cursor=${w.cursor} returned=${w.returned}/${w.totalSteps} (prev=${w.previousCursor ?? "none"}, next=${w.nextCursor ?? "none"})`,
      );
      for (const item of w.items.slice(0, 10)) {
        lines.push(`  [${item.cursor}] ${item.location} (${item.roomTitle}${item.repeatVisit > 1 ? ` #${item.repeatVisit}` : ""}) ${item.label}${item.target ? ` -> ${item.target}` : ""}`);
      }
    } else if (payload.evidenceReason) {
      lines.push(`Reason: ${payload.evidenceReason}`);
    }
    return lines.join("\n");
  }
  if (commandKey === "rounds.analyze") {
    const cov = payload.replayCoverage;
    const ci = payload.overall?.confidenceInterval;
    const ciText = ci?.available ? `[${ci.lower.toFixed(2)}, ${ci.upper.toFixed(2)}]` : "unavailable";
    const lines = [
      `Analyze ${payload.seriesId}: R${payload.baseline.round} -> R${payload.comparison.round} (${payload.direction}) | pairs=${payload.overall.pairs} delta=${payload.overall.meanDelta?.toFixed(2) ?? "—"} 95% CI=${ciText}`,
      `Selection: ${payload.selection.selectedCount}/${payload.selection.characterCandidateCount} (char=${payload.selection.characterFilter}, mode=${payload.selection.mode}) | Coverage: analyzed=${cov.analyzedPairs}/${cov.requestedPairs} eligible=${cov.inWindowEligiblePairs} outside=${cov.outsideRetention.count} unavailable=${cov.unavailable.count} failed=${cov.invalidOrFailedReconstruction.count} timedOut=${cov.timedOut.count} unattempted=${cov.unattempted.count}`,
      `Findings: ${payload.findings.length}/${payload.findingsPagination?.total ?? payload.findings.length} recurring patterns across ${payload.opportunities.length}/${payload.opportunitiesPagination?.total ?? payload.opportunities.length} qualifying opportunity groups`,
    ];
    return lines.join("\n");
  }
  if (commandKey === "swarm.provision-controller") {
    return `Provisioned controller key for room '${payload.scope.room}' (${payload.scope.admin.slice(0, 12)}) in ${payload.profileDir}`;
  }
  if (commandKey === "research.create" || commandKey === "research.update") {
    const r = payload.record;
    return [
      `Investigation ${r.id} (${r.status}) | title=${r.title ?? "untitled"} | evidence=${r.evidence.length} | observations=${r.observations.length}`,
      `Archive: ${payload.archiveDir} | series=${r.provenance?.resolvedSeriesIds?.join(", ") || "none"} | missing=${r.provenance?.missing?.join(", ") || "none"}`,
    ].join("\n");
  }
  if (commandKey === "research.list") {
    const lines = [
      `Archive: ${payload.archiveDir} | Investigations: ${payload.returned}/${payload.total}${payload.malformed?.length ? ` (malformed=${payload.malformed.length})` : ""}`,
    ];
    for (const inv of payload.investigations ?? []) {
      lines.push(`- ${inv.id} (${inv.status}) | ${inv.title ?? "untitled"} | evidence=${inv.evidenceCount} | series=${inv.linkedSeriesIds.join(", ") || "none"}`);
    }
    return lines.join("\n");
  }
  if (commandKey === "research.show") {
    if (payload.evidence) {
      const ev = payload.evidence;
      return [
        `Evidence ${ev.evidenceId} (${ev.kind}) in ${ev.investigationId} | status=${ev.preservation?.status ?? "unknown"}`,
        `Scope: room=${ev.scope?.room ?? "?"} engine=${ev.scope?.engineVersion?.slice(0, 12) ?? "?"} | capturedAt=${ev.capturedAt} observedAt=${ev.observedAt ?? "null"}`,
      ].join("\n");
    }
    const r = payload.record;
    const lines = [
      `Investigation ${r.id} (${r.status}) | ${r.title ?? "untitled"}`,
      `Hypothesis: ${r.hypothesis ?? "—"}`,
      `Primary metric: ${r.primaryMetric ?? "—"} | Controls: ${r.controls ?? "—"}`,
      `Revisions: code=${r.revisions?.code?.commit?.slice(0, 12) ?? "missing"} (${r.revisions?.code?.source ?? "missing"}) | engine=${r.revisions?.engine?.engineVersion?.slice(0, 12) ?? "missing"} (${r.revisions?.engine?.source ?? "missing"})`,
      `Evidence (${r.evidence.length}): ${r.evidence.map((e) => `${e.evidenceId}[${e.kind}:${e.preservation?.status ?? "?"}]`).join(", ") || "none"}`,
    ];
    if (r.conclusion) lines.push(`Conclusion: ${r.conclusion}`);
    if (r.nextQuestion) lines.push(`Next question: ${r.nextQuestion}`);
    return lines.join("\n");
  }
  if (commandKey === "research.capture") {
    const ref = payload.reference;
    return [
      `Captured ${ref.kind} evidence ${ref.evidenceId} into ${payload.record.id} | preservation=${ref.preservation.status}`,
      `Scope: room=${ref.scope.room} engine=${ref.scope.engineVersion.slice(0, 12)} | sha256=${ref.sha256.slice(0, 12)} | capturedAt=${ref.capturedAt} observedAt=${ref.observedAt ?? "null"}`,
    ].join("\n");
  }
  if (commandKey === "research.reproduce") {
    const ci = payload.overall?.confidenceInterval;
    const ciText = ci?.available ? `[${ci.lower.toFixed(2)}, ${ci.upper.toFixed(2)}]` : "unavailable";
    return [
      `Offline reproduction VERIFIED for ${payload.investigationId} (${payload.evidenceId})`,
      `${payload.seriesId} R${payload.baseline.round} -> R${payload.comparison.round} (${payload.direction}) | pairs=${payload.matchedPairs} | delta=${payload.overall.meanDelta?.toFixed(2) ?? "—"} | 95% CI=${ciText} | caps=${payload.overall.caps.baseline}/${payload.overall.caps.comparison}`,
    ].join("\n");
  }
  return JSON.stringify(payload, null, 2);
}

function printResult(payload, jsonMode, commandKey = null) {
  if (jsonMode) {
    process.stdout.write(`${JSON.stringify(payload)}\n`);
    return;
  }
  if (!payload.ok) {
    process.stderr.write(`Error [${payload.error?.code ?? "ERROR"}]: ${payload.error?.message ?? "Unknown error"}\n`);
    return;
  }
  if (commandKey) {
    process.stdout.write(`${formatHumanReport(commandKey, payload)}\n`);
    return;
  }
  process.stdout.write(`${JSON.stringify(payload, null, 2)}\n`);
}

async function readStartupError(path) {
  try {
    const raw = await readFile(path, "utf8");
    const parsed = JSON.parse(raw);
    if (parsed?.code && parsed?.message) return parsed;
  } catch {
    // No startup error recorded.
  }
  return null;
}

async function waitForDaemonExit(pid, timeoutMs = 10_000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (!isPidAlive(pid)) return true;
    await delay(50);
  }
  return !isPidAlive(pid);
}

async function handleStart(options) {
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  const config = await loadConfigFile(options.config, stateDir);
  if (options.chrome) config.chrome = options.chrome;

  // Validate invite file upfront without putting the secret in runtime config or argv.
  if (config.inviteFile) {
    await readInviteFile(config.inviteFile);
  }

  // Check if already running on this stateDir or profileDir.
  if (await probeDaemonSocket(paths.socketPath)) {
    throw new SpireError("ALREADY_RUNNING", "Observer daemon is already running for this state directory.");
  }
  const existingProfileLock = await readLockFile(profileLockPath(config.profileDir));
  if (existingProfileLock?.record) {
    const owner = existingProfileLock.record;
    if ((owner.socketPath && await probeDaemonSocket(owner.socketPath)) ||
        (isPidAlive(owner.pid) && isSpireDaemonPid(owner.pid))) {
      throw new SpireError("PROFILE_LOCKED", `Profile ${config.profileDir} is already owned by observer daemon pid ${owner.pid}.`);
    }
  }

  await mkdir(paths.runtimeDir, { recursive: true, mode: 0o700 });
  await chmod(paths.runtimeDir, 0o700).catch(() => {});

  const launchId = randomUUID();
  const launchConfigPath = join(paths.runtimeDir, `launch-${launchId}.json`);
  const launchErrorPath = join(paths.runtimeDir, `err-${launchId}.json`);

  await writeFile(
    launchConfigPath,
    JSON.stringify({ stateDir: paths.stateDir, config, startupErrorPath: launchErrorPath }),
    { mode: 0o600 },
  );
  await chmod(launchConfigPath, 0o600).catch(() => {});

  const child = spawn(process.execPath, [DAEMON_SCRIPT], {
    detached: true,
    stdio: "ignore",
    env: {
      ...process.env,
      SPIRE_DAEMON_CONFIG_PATH: launchConfigPath,
    },
  });
  const daemonPid = child.pid;
  child.unref();

  try {
    const deadline = Date.now() + 60_000;
    while (Date.now() < deadline) {
      if (!isPidAlive(daemonPid)) {
        const recorded = await readStartupError(launchErrorPath);
        if (recorded) {
          throw new SpireError(recorded.code, recorded.message);
        }
        if (await probeDaemonSocket(paths.socketPath)) {
          throw new SpireError("ALREADY_RUNNING", "Another observer daemon won startup for this state directory.");
        }
        throw new SpireError("STARTUP_FAILED", "Observer daemon exited before becoming ready.");
      }

      try {
        const status = await sendIpcRequest(paths.socketPath, "status", { timeoutMs: 5_000 });
        if (status?.ok && status.daemon?.pid === daemonPid && status.daemon?.state === "running") {
          return status;
        }
        if (status?.ok && status.daemon?.pid && status.daemon.pid !== daemonPid) {
          throw new SpireError("ALREADY_RUNNING", "Another observer daemon already owns this state directory.");
        }
        if (status && !status.ok) {
          throw new SpireError(status.error?.code ?? "STARTUP_FAILED", status.error?.message ?? "Daemon startup failed.");
        }
      } catch (error) {
        if (!(error instanceof SpireError) || error.code !== "DAEMON_NOT_RUNNING") {
          throw error;
        }
      }

      await delay(75);
    }
    throw new SpireError("STARTUP_TIMEOUT", "Timed out waiting for observer daemon startup.");
  } finally {
    await unlink(launchConfigPath).catch(() => {});
    await unlink(launchErrorPath).catch(() => {});
  }
}

async function handleStatus(options) {
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  try {
    return await sendIpcRequest(paths.socketPath, "status", { timeoutMs: 10_000 });
  } catch (error) {
    if (error instanceof SpireError && error.code === "DAEMON_NOT_RUNNING") {
      return buildStoppedStatus({ paths, alreadyStopped: true });
    }
    throw error;
  }
}

async function handleReconnect(options) {
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  return await sendIpcRequest(paths.socketPath, "reconnect", { timeoutMs: 60_000 });
}

async function handleStop(options) {
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  let daemonPid = null;
  const lock = await readLockFile(paths.stateLockPath);
  if (lock?.record?.pid) daemonPid = lock.record.pid;

  try {
    const response = await sendIpcRequest(paths.socketPath, "stop", { timeoutMs: 15_000 });
    if (daemonPid) {
      await waitForDaemonExit(daemonPid, 10_000);
    }
    return response;
  } catch (error) {
    if (error instanceof SpireError && error.code === "DAEMON_NOT_RUNNING") {
      // Clean up stale socket/lock ONLY through the shared exclusive state ownership path.
      if (daemonPid && isPidAlive(daemonPid) && isSpireDaemonPid(daemonPid)) {
        try { process.kill(daemonPid, "SIGTERM"); } catch {}
        await waitForDaemonExit(daemonPid, 5_000);
      }
      const cleanup = await cleanupStaleState(paths, { probeSocket: probeDaemonSocket });
      if (!cleanup.cleaned) {
        // A concurrent daemon took ownership; try stopping it via IPC without touching its socket.
        try {
          const response = await sendIpcRequest(paths.socketPath, "stop", { timeoutMs: 15_000 });
          const nextPid = cleanup.conflict?.details?.pid;
          if (nextPid) await waitForDaemonExit(nextPid, 10_000);
          return response;
        } catch (retryError) {
          if (retryError instanceof SpireError && retryError.code === "DAEMON_NOT_RUNNING") {
            return buildStoppedStatus({ paths, alreadyStopped: true });
          }
          throw retryError;
        }
      }
      return buildStoppedStatus({ paths, alreadyStopped: true });
    }
    throw error;
  }
}

async function handleExperimentsList(options, restPositionals) {
  if (restPositionals.length > 0) {
    throw new SpireError("BAD_ARGS", `Unexpected arguments for 'experiments list'.\n${USAGE}`);
  }
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  const params = {};
  if (options.limit !== undefined) {
    params.limit = parseStrictInt(options.limit, "--limit", { min: 1, max: 100 });
  }
  return await sendIpcRequest(paths.socketPath, "experiments.list", { params, timeoutMs: 20_000 });
}

async function handleExperimentsShow(options, restPositionals) {
  if (restPositionals.length !== 1) {
    throw new SpireError("BAD_ARGS", `Expected exactly one SERIES argument for 'experiments show'.\n${USAGE}`);
  }
  const seriesId = restPositionals[0].trim();
  if (!seriesId) {
    throw new SpireError("BAD_ARGS", "SERIES must be non-empty.");
  }
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  const params = { seriesId };
  if (options.limit !== undefined) {
    params.limit = parseStrictInt(options.limit, "--limit", { min: 1, max: 50 });
  }
  if (options["before-round"] !== undefined) {
    params.beforeRound = parseStrictInt(options["before-round"], "--before-round", { min: 1 });
  }
  return await sendIpcRequest(paths.socketPath, "experiments.show", { params, timeoutMs: 20_000 });
}

async function handleExperimentsBehavior(options, restPositionals) {
  if (restPositionals.length !== 1) {
    throw new SpireError("BAD_ARGS", `Expected exactly one SERIES argument for 'experiments behavior'.\n${USAGE}`);
  }
  const seriesId = restPositionals[0].trim();
  if (!seriesId) {
    throw new SpireError("BAD_ARGS", "SERIES must be non-empty.");
  }
  const params = { seriesId };
  if (options["from-round"] !== undefined) {
    params.fromRound = parseStrictInt(options["from-round"], "--from-round", { min: 1 });
  }
  if (options["to-round"] !== undefined) {
    params.toRound = parseStrictInt(options["to-round"], "--to-round", { min: 1 });
  }
  if (params.fromRound !== undefined && params.toRound !== undefined) {
    if (params.fromRound > params.toRound) {
      throw new SpireError("BAD_ARGS", `--from-round (${params.fromRound}) cannot exceed --to-round (${params.toRound}).`);
    }
    const span = params.toRound - params.fromRound + 1;
    if (span > MAX_BEHAVIOR_ROUND_SPAN) {
      throw new SpireError(
        "RANGE_TOO_LARGE",
        `Requested round range (${params.fromRound}..${params.toRound}, ${span} rounds) exceeds maximum span of ${MAX_BEHAVIOR_ROUND_SPAN} rounds. Narrow --from-round/--to-round or paginate in chunks of at most ${MAX_BEHAVIOR_ROUND_SPAN} rounds.`,
      );
    }
  }
  if (options.character !== undefined) {
    const ch = options.character.trim();
    if (!VALID_BEHAVIOR_CHARACTERS.includes(ch)) {
      throw new SpireError("BAD_ARGS", `--character must be one of: ${VALID_BEHAVIOR_CHARACTERS.join(", ")}.`);
    }
    params.character = ch;
  }
  if (options["min-offers"] !== undefined) {
    params.minOffers = parseStrictInt(options["min-offers"], "--min-offers", { min: 0 });
  }
  if (options["table-limit"] !== undefined) {
    params.tableLimit = parseStrictInt(options["table-limit"], "--table-limit", { min: 1, max: MAX_BEHAVIOR_TABLE_LIMIT });
  }
  if (options["timeout-ms"] !== undefined) {
    params.timeoutMs = parseStrictInt(options["timeout-ms"], "--timeout-ms", { min: 1, max: MAX_BEHAVIOR_TIMEOUT_MS });
  }
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  const ipcTimeoutMs = (params.timeoutMs ?? DEFAULT_BEHAVIOR_TIMEOUT_MS) + 15_000;
  return await sendIpcRequest(paths.socketPath, "experiments.behavior", { params, timeoutMs: ipcTimeoutMs });
}

async function handleExperimentsPreview(options, restPositionals) {
  if (restPositionals.length > 0) {
    throw new SpireError("BAD_ARGS", `Unexpected arguments for 'experiments preview'.\n${USAGE}`);
  }
  const config = await loadLaunchConfigFile(options.config);
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  const params = { config };
  if (options["schedule-limit"] !== undefined) {
    params.scheduleLimit = parseStrictInt(options["schedule-limit"], "--schedule-limit", { min: 1, max: 50 });
  }
  return await sendIpcRequest(paths.socketPath, "experiments.preview", { params, timeoutMs: 20_000 });
}

async function handleProvisionController(options) {
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  const config = await loadConfigFile(options.config, stateDir);
  if (config.mode !== "controller") {
    throw new SpireError("INVALID_CONFIG", "provision-controller requires a controller config with mode: 'controller'.");
  }
  if (options.chrome) config.chrome = options.chrome;
  if (!options["key-file"]) {
    throw new SpireError("BAD_ARGS", "Missing --key-file PATH for 'swarm provision-controller'.");
  }
  const backup = await readAdminKeyFile(options["key-file"]);
  if (backup.room !== config.room || backup.publicKey !== config.admin) {
    throw new SpireError(
      "KEY_MISMATCH",
      `Admin key backup (room='${backup.room}', admin=${backup.publicKey.slice(0, 12)}) does not match controller config (room='${config.room}', admin=${config.admin.slice(0, 12)}).`,
    );
  }

  if (await probeDaemonSocket(paths.socketPath)) {
    throw new SpireError("ALREADY_RUNNING", "Stop the daemon before provisioning controller credentials.");
  }

  await mkdir(paths.runtimeDir, { recursive: true, mode: 0o700 });
  await chmod(paths.runtimeDir, 0o700).catch(() => {});

  const lockRecord = {
    pid: process.pid,
    instanceId: randomUUID(),
    startedAt: Date.now(),
    stateDir: paths.stateDir,
    profileDir: config.profileDir,
    socketPath: paths.socketPath,
  };

  let stateLock;
  let profileLock;
  let chrome;
  try {
    stateLock = await acquireLock(paths.stateLockPath, lockRecord, {
      probeSocket: probeDaemonSocket,
      codeOnConflict: "ALREADY_RUNNING",
    });
    const profLock = profileLockPath(config.profileDir);
    if (profLock !== paths.stateLockPath) {
      profileLock = await acquireLock(profLock, lockRecord, {
        probeSocket: probeDaemonSocket,
        codeOnConflict: "PROFILE_LOCKED",
      });
    }

    const signalingOrigin = new URL(config.signaling ?? config.origin.replace(/^http/, "ws")).origin;
    const storageKey = `spire-admin:${signalingOrigin}/${config.room}`;

    chrome = await launchObserverChrome({
      profileDir: config.profileDir,
      chromePath: config.chrome,
    });
    await chrome.provisionOriginLocalStorage(config.origin, storageKey, JSON.stringify(backup));
    await chrome.shutdown();
    chrome = null;

    return {
      ok: true,
      schemaVersion: 1,
      observedAt: Date.now(),
      provisioned: true,
      profileDir: config.profileDir,
      scope: {
        origin: config.origin,
        room: config.room,
        admin: config.admin,
        engineVersion: config.engineVersion,
      },
    };
  } finally {
    if (chrome) await chrome.shutdown().catch(() => {});
    if (profileLock) await profileLock.release().catch(() => {});
    if (stateLock) await stateLock.release().catch(() => {});
  }
}

async function handleExperimentsLaunch(options, restPositionals) {
  if (restPositionals.length > 0) {
    throw new SpireError("BAD_ARGS", `Unexpected arguments for 'experiments launch'.\n${USAGE}`);
  }
  const requestId = validateRequestId(options["request-id"]);
  const config = await loadLaunchConfigFile(options.config);
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  return await sendIpcRequest(paths.socketPath, "experiments.launch", {
    params: { config, requestId },
    timeoutMs: 60_000,
  });
}

async function handleExperimentsExtend(options, restPositionals) {
  if (restPositionals.length !== 1) {
    throw new SpireError("BAD_ARGS", `Expected SERIES for 'experiments extend'.\n${USAGE}`);
  }
  const seriesId = restPositionals[0].trim();
  if (!seriesId) {
    throw new SpireError("BAD_ARGS", "SERIES must be non-empty.");
  }
  const rounds = parseStrictInt(options.rounds, "--rounds", { min: 1, max: 1000 });
  const requestId = validateRequestId(options["request-id"]);
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  return await sendIpcRequest(paths.socketPath, "experiments.extend", {
    params: { seriesId, rounds, requestId },
    timeoutMs: 60_000,
  });
}

async function handleExperimentsPauseOrResume(action, options, restPositionals) {
  const label = action === "experiments.pause" ? "experiments pause" : "experiments resume";
  if (restPositionals.length !== 1) {
    throw new SpireError("BAD_ARGS", `Expected SERIES for '${label}'.\n${USAGE}`);
  }
  const seriesId = restPositionals[0].trim();
  if (!seriesId) {
    throw new SpireError("BAD_ARGS", "SERIES must be non-empty.");
  }
  const requestId = validateRequestId(options["request-id"]);
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  return await sendIpcRequest(paths.socketPath, action, {
    params: { seriesId, requestId },
    timeoutMs: 60_000,
  });
}

async function handleRoundsCompare(options, restPositionals) {
  if (restPositionals.length !== 3) {
    throw new SpireError(
      "BAD_ARGS",
      `Expected SERIES BASELINE_ROUND COMPARISON_ROUND for 'rounds compare'.\n${USAGE}`,
    );
  }
  const [rawSeries, rawBaseline, rawComparison] = restPositionals;
  const seriesId = rawSeries.trim();
  if (!seriesId) {
    throw new SpireError("BAD_ARGS", "SERIES must be non-empty.");
  }
  const baselineRound = parseStrictInt(rawBaseline, "BASELINE_ROUND", { min: 1 });
  const comparisonRound = parseStrictInt(rawComparison, "COMPARISON_ROUND", { min: 1 });
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  const params = { seriesId, baselineRound, comparisonRound };
  if (options.seed !== undefined && options.seed.length > 0) {
    if (options.seed.length > 1) {
      throw new SpireError("BAD_ARGS", "'rounds compare' accepts at most one --seed option.");
    }
    params.seed = parseStrictInt(options.seed[0], "--seed", { min: 0 });
  }
  return await sendIpcRequest(paths.socketPath, "rounds.compare", { params, timeoutMs: 20_000 });
}

async function handleRoundsReplay(options, restPositionals) {
  if (restPositionals.length !== 2) {
    throw new SpireError("BAD_ARGS", `Expected SERIES ROUND for 'rounds replay'.\n${USAGE}`);
  }
  const [rawSeries, rawRound] = restPositionals;
  const seriesId = rawSeries.trim();
  if (!seriesId) {
    throw new SpireError("BAD_ARGS", "SERIES must be non-empty.");
  }
  const round = parseStrictInt(rawRound, "ROUND", { min: 1 });
  if (!options.seed || options.seed.length !== 1) {
    throw new SpireError("BAD_ARGS", "'rounds replay' requires exactly one --seed SEED.");
  }
  const seed = parseStrictInt(options.seed[0], "--seed", { min: 0 });
  const params = { seriesId, round, seed };
  if (options.phase !== undefined) {
    const phase = options.phase.trim();
    if (!VALID_REPLAY_PHASES.includes(phase)) {
      throw new SpireError("BAD_ARGS", `--phase must be one of: ${VALID_REPLAY_PHASES.join(", ")}.`);
    }
    params.phase = phase;
  }
  if (options.cursor !== undefined) {
    params.cursor = parseStrictInt(options.cursor, "--cursor", { min: 0 });
  }
  if (options["window-size"] !== undefined) {
    params.windowSize = parseStrictInt(options["window-size"], "--window-size", { min: 1, max: MAX_REPLAY_WINDOW_SIZE });
  }
  if (options["timeout-ms"] !== undefined) {
    params.timeoutMs = parseStrictInt(options["timeout-ms"], "--timeout-ms", { min: 1, max: MAX_REPLAY_TIMEOUT_MS });
  }
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  const ipcTimeoutMs = (params.timeoutMs ?? DEFAULT_REPLAY_TIMEOUT_MS) + 15_000;
  return await sendIpcRequest(paths.socketPath, "rounds.replay", { params, timeoutMs: ipcTimeoutMs });
}

async function handleRoundsAnalyze(options, restPositionals) {
  if (restPositionals.length !== 3) {
    throw new SpireError(
      "BAD_ARGS",
      `Expected SERIES BASELINE_ROUND COMPARISON_ROUND for 'rounds analyze'.\n${USAGE}`,
    );
  }
  const [rawSeries, rawBaseline, rawComparison] = restPositionals;
  const seriesId = rawSeries.trim();
  if (!seriesId) {
    throw new SpireError("BAD_ARGS", "SERIES must be non-empty.");
  }
  const baselineRound = parseStrictInt(rawBaseline, "BASELINE_ROUND", { min: 1 });
  const comparisonRound = parseStrictInt(rawComparison, "COMPARISON_ROUND", { min: 1 });
  const params = { seriesId, baselineRound, comparisonRound };
  if (options.limit !== undefined) {
    params.limit = parseStrictInt(options.limit, "--limit", { min: 1, max: MAX_ANALYZE_LIMIT });
  }
  if (options.character !== undefined) {
    const ch = options.character.trim();
    if (!VALID_REPLAY_CHARACTERS.includes(ch)) {
      throw new SpireError("BAD_ARGS", `--character must be one of: ${VALID_REPLAY_CHARACTERS.join(", ")}.`);
    }
    params.character = ch;
  }
  if (options.seed !== undefined && options.seed.length > 0) {
    const rawTokens = options.seed.flatMap((entry) => entry.split(",").map((s) => s.trim()).filter((s) => s.length > 0));
    if (rawTokens.length === 0 || rawTokens.length > MAX_ANALYZE_SEEDS) {
      throw new SpireError("BAD_ARGS", `--seed must provide between 1 and ${MAX_ANALYZE_SEEDS} seeds.`);
    }
    params.seeds = rawTokens.map((tok) => parseStrictInt(tok, "--seed", { min: 0 }));
  }
  if (options["example-limit"] !== undefined) {
    params.exampleLimit = parseStrictInt(options["example-limit"], "--example-limit", { min: 1, max: MAX_ANALYZE_EXAMPLE_LIMIT });
  }
  if (options["finding-id"] !== undefined) params.findingId = options["finding-id"];
  if (options["example-offset"] !== undefined) params.exampleOffset = parseStrictInt(options["example-offset"], "--example-offset", { min: 0 });
  if (options["finding-limit"] !== undefined) {
    params.findingLimit = parseStrictInt(options["finding-limit"], "--finding-limit", { min: 1, max: MAX_ANALYZE_FINDING_LIMIT });
  }
  if (options["finding-offset"] !== undefined) {
    params.findingOffset = parseStrictInt(options["finding-offset"], "--finding-offset", { min: 0 });
  }
  if (options["opportunity-limit"] !== undefined) {
    params.opportunityLimit = parseStrictInt(options["opportunity-limit"], "--opportunity-limit", { min: 1, max: MAX_ANALYZE_OPPORTUNITY_LIMIT });
  }
  if (options["opportunity-offset"] !== undefined) {
    params.opportunityOffset = parseStrictInt(options["opportunity-offset"], "--opportunity-offset", { min: 0 });
  }
  if (options["timeout-ms"] !== undefined) {
    params.timeoutMs = parseStrictInt(options["timeout-ms"], "--timeout-ms", { min: 1, max: MAX_ANALYZE_TIMEOUT_MS });
  }
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  const ipcTimeoutMs = (params.timeoutMs ?? DEFAULT_ANALYZE_TIMEOUT_MS) + 20_000;
  return await sendIpcRequest(paths.socketPath, "rounds.analyze", { params, timeoutMs: ipcTimeoutMs });
}

async function handleRoundsWait(options, restPositionals) {
  if (restPositionals.length !== 2) {
    throw new SpireError("BAD_ARGS", `Expected SERIES ROUND for 'rounds wait'.\n${USAGE}`);
  }
  const [rawSeries, rawRound] = restPositionals;
  const seriesId = rawSeries.trim();
  if (!seriesId) {
    throw new SpireError("BAD_ARGS", "SERIES must be non-empty.");
  }
  const round = parseStrictInt(rawRound, "ROUND", { min: 1 });
  const timeoutMs = parseStrictInt(options["timeout-ms"], "--timeout-ms", { min: 1, max: 86_400_000 });
  const stallMs = options["stall-ms"] !== undefined
    ? parseStrictInt(options["stall-ms"], "--stall-ms", { min: 1, max: 86_400_000 })
    : DEFAULT_STALL_WINDOW_MS;
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  return await waitForRound({
    poll: ({ timeoutMs: pollTimeoutMs, signal }) => sendIpcRequest(paths.socketPath, "rounds.progress", {
      params: { seriesId, round },
      timeoutMs: pollTimeoutMs,
      signal,
    }),
    seriesId,
    round,
    timeoutMs,
    stallMs,
  });
}

function buildResearchPatchFromOptions(options, baseInput = {}) {
  const merged = { ...baseInput };
  if (options.id !== undefined) merged.id = options.id;
  if (options.title !== undefined) merged.title = options.title;
  if (options.hypothesis !== undefined) merged.hypothesis = options.hypothesis;
  if (options.controls !== undefined) merged.controls = options.controls;
  if (options["primary-metric"] !== undefined) merged.primaryMetric = options["primary-metric"];
  if (options.status !== undefined) merged.status = options.status;
  if (options["engine-version"] !== undefined) merged.engineVersion = options["engine-version"];
  if (options["code-revision"] !== undefined) merged.codeRevision = options["code-revision"];
  if (options.observation !== undefined) merged.observation = options.observation;
  if (options.conclusion !== undefined) merged.conclusion = options.conclusion;
  if (options["next-question"] !== undefined) merged.nextQuestion = options["next-question"];
  return merged;
}

function extractExpectedScopeOptions(options) {
  const scope = {};
  if (options["expected-engine-version"] !== undefined) scope.engineVersion = options["expected-engine-version"].trim();
  if (options["expected-room"] !== undefined) scope.room = options["expected-room"].trim();
  if (options["expected-admin"] !== undefined) scope.admin = options["expected-admin"].trim();
  return Object.keys(scope).length > 0 ? scope : null;
}

async function handleResearchCreate(options, restPositionals) {
  if (restPositionals.length > 0) {
    throw new SpireError("BAD_ARGS", `Unexpected positional arguments for 'research create'.\n${USAGE}`);
  }
  const archiveDir = resolveArchiveDir(options["archive-dir"]);
  const fileInput = options.input ? await readJsonInputFile(options.input) : {};
  const input = buildResearchPatchFromOptions(options, fileInput);
  const { record } = await createInvestigation(archiveDir, input);
  return {
    ok: true,
    schemaVersion: DAEMON_SCHEMA_VERSION,
    archiveDir,
    record,
  };
}

async function handleResearchUpdate(options, restPositionals) {
  if (restPositionals.length !== 1) {
    throw new SpireError("BAD_ARGS", `Expected ID for 'research update'.\n${USAGE}`);
  }
  const id = restPositionals[0].trim();
  const archiveDir = resolveArchiveDir(options["archive-dir"]);
  const fileInput = options.input ? await readJsonInputFile(options.input) : {};
  const patch = buildResearchPatchFromOptions(options, fileInput);
  const { record } = await updateInvestigation(archiveDir, id, patch);
  return {
    ok: true,
    schemaVersion: DAEMON_SCHEMA_VERSION,
    archiveDir,
    record,
  };
}

async function handleResearchList(options, restPositionals) {
  if (restPositionals.length > 0) {
    throw new SpireError("BAD_ARGS", `Unexpected positional arguments for 'research list'.\n${USAGE}`);
  }
  const archiveDir = resolveArchiveDir(options["archive-dir"]);
  const limit = options.limit !== undefined
    ? parseStrictInt(options.limit, "--limit", { min: 1, max: MAX_LIST_INVESTIGATIONS })
    : 50;
  const status = options.status !== undefined ? options.status.trim() : null;
  const listed = await listInvestigations(archiveDir, { limit, status });
  return {
    ok: true,
    schemaVersion: DAEMON_SCHEMA_VERSION,
    ...listed,
  };
}

async function handleResearchShow(options, restPositionals) {
  if (restPositionals.length !== 1) {
    throw new SpireError("BAD_ARGS", `Expected ID for 'research show'.\n${USAGE}`);
  }
  const id = restPositionals[0].trim();
  const archiveDir = resolveArchiveDir(options["archive-dir"]);
  if (options["evidence-id"] !== undefined) {
    const { record, reference, evidence } = await readEvidence(archiveDir, id, options["evidence-id"]);
    return {
      ok: true,
      schemaVersion: DAEMON_SCHEMA_VERSION,
      archiveDir,
      investigationId: record.id,
      reference,
      evidence,
    };
  }
  const { record } = await readInvestigation(archiveDir, id, { verifyEvidenceFiles: true });
  return {
    ok: true,
    schemaVersion: DAEMON_SCHEMA_VERSION,
    archiveDir,
    record,
  };
}

async function handleResearchCapture(options, restPositionals) {
  if (restPositionals.length < 2) {
    throw new SpireError(
      "BAD_ARGS",
      `Expected <ID> <compare|behavior|replay|analyze> ... for 'research capture'.\n${USAGE}`,
    );
  }
  const [rawId, kind, ...kindArgs] = restPositionals;
  const investigationId = rawId.trim();
  const archiveDir = resolveArchiveDir(options["archive-dir"]);
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  const label = options.label ?? null;
  const expectedScope = extractExpectedScopeOptions(options);

  let captured;
  if (kind === "compare") {
    if (kindArgs.length !== 3) {
      throw new SpireError("BAD_ARGS", "Expected SERIES BASELINE_ROUND COMPARISON_ROUND for 'research capture <ID> compare'.");
    }
    const [rawSeries, rawBaseline, rawComparison] = kindArgs;
    const params = {
      seriesId: rawSeries.trim(),
      baselineRound: parseStrictInt(rawBaseline, "BASELINE_ROUND", { min: 1 }),
      comparisonRound: parseStrictInt(rawComparison, "COMPARISON_ROUND", { min: 1 }),
    };
    if (options.seed !== undefined && options.seed.length > 0) {
      if (options.seed.length > 1) {
        throw new SpireError("BAD_ARGS", "'research capture ... compare' accepts at most one --seed option.");
      }
      params.seed = parseStrictInt(options.seed[0], "--seed", { min: 0 });
    }
    captured = await captureCompareEvidence({
      archiveDir,
      investigationId,
      ipcRequest: (action, p) => sendIpcRequest(paths.socketPath, action, { params: p, timeoutMs: 30_000 }),
      params,
      label,
      expectedScope,
    });
  } else if (kind === "behavior") {
    if (kindArgs.length !== 1) {
      throw new SpireError("BAD_ARGS", "Expected SERIES for 'research capture <ID> behavior'.");
    }
    const params = { seriesId: kindArgs[0].trim() };
    if (options["from-round"] !== undefined) params.fromRound = parseStrictInt(options["from-round"], "--from-round", { min: 1 });
    if (options["to-round"] !== undefined) params.toRound = parseStrictInt(options["to-round"], "--to-round", { min: 1 });
    if (options.character !== undefined) {
      const ch = options.character.trim();
      if (!VALID_BEHAVIOR_CHARACTERS.includes(ch)) {
        throw new SpireError("BAD_ARGS", `--character must be one of: ${VALID_BEHAVIOR_CHARACTERS.join(", ")}.`);
      }
      params.character = ch;
    }
    if (options["min-offers"] !== undefined) params.minOffers = parseStrictInt(options["min-offers"], "--min-offers", { min: 0 });
    if (options["table-limit"] !== undefined) params.tableLimit = parseStrictInt(options["table-limit"], "--table-limit", { min: 1, max: MAX_BEHAVIOR_TABLE_LIMIT });
    if (options["timeout-ms"] !== undefined) params.timeoutMs = parseStrictInt(options["timeout-ms"], "--timeout-ms", { min: 1, max: MAX_BEHAVIOR_TIMEOUT_MS });
    const ipcTimeoutMs = (params.timeoutMs ?? DEFAULT_BEHAVIOR_TIMEOUT_MS) + 15_000;
    captured = await captureBehaviorEvidence({
      archiveDir,
      investigationId,
      ipcRequest: (action, p) => sendIpcRequest(paths.socketPath, action, { params: p, timeoutMs: ipcTimeoutMs }),
      params,
      label,
      expectedScope,
    });
  } else if (kind === "replay") {
    if (kindArgs.length !== 2) {
      throw new SpireError("BAD_ARGS", "Expected SERIES ROUND for 'research capture <ID> replay'.");
    }
    const [rawSeries, rawRound] = kindArgs;
    if (!options.seed || options.seed.length !== 1) {
      throw new SpireError("BAD_ARGS", "'research capture ... replay' requires exactly one --seed SEED.");
    }
    const params = {
      seriesId: rawSeries.trim(),
      round: parseStrictInt(rawRound, "ROUND", { min: 1 }),
      seed: parseStrictInt(options.seed[0], "--seed", { min: 0 }),
    };
    if (options.phase !== undefined) {
      const phase = options.phase.trim();
      if (!VALID_REPLAY_PHASES.includes(phase)) {
        throw new SpireError("BAD_ARGS", `--phase must be one of: ${VALID_REPLAY_PHASES.join(", ")}.`);
      }
      params.phase = phase;
    }
    if (options.cursor !== undefined) params.cursor = parseStrictInt(options.cursor, "--cursor", { min: 0 });
    if (options["window-size"] !== undefined) params.windowSize = parseStrictInt(options["window-size"], "--window-size", { min: 1, max: MAX_REPLAY_WINDOW_SIZE });
    if (options["timeout-ms"] !== undefined) params.timeoutMs = parseStrictInt(options["timeout-ms"], "--timeout-ms", { min: 1, max: MAX_REPLAY_TIMEOUT_MS });
    const ipcTimeoutMs = (params.timeoutMs ?? DEFAULT_REPLAY_TIMEOUT_MS) + 15_000;
    captured = await captureReplayEvidence({
      archiveDir,
      investigationId,
      ipcRequest: (action, p) => sendIpcRequest(paths.socketPath, action, { params: p, timeoutMs: ipcTimeoutMs }),
      params,
      label,
      expectedScope,
    });
  } else if (kind === "analyze") {
    if (kindArgs.length !== 3) {
      throw new SpireError("BAD_ARGS", "Expected SERIES BASELINE_ROUND COMPARISON_ROUND for 'research capture <ID> analyze'.");
    }
    const [rawSeries, rawBaseline, rawComparison] = kindArgs;
    const params = {
      seriesId: rawSeries.trim(),
      baselineRound: parseStrictInt(rawBaseline, "BASELINE_ROUND", { min: 1 }),
      comparisonRound: parseStrictInt(rawComparison, "COMPARISON_ROUND", { min: 1 }),
    };
    if (options.limit !== undefined) params.limit = parseStrictInt(options.limit, "--limit", { min: 1, max: MAX_ANALYZE_LIMIT });
    if (options.character !== undefined) {
      const ch = options.character.trim();
      if (!VALID_REPLAY_CHARACTERS.includes(ch)) {
        throw new SpireError("BAD_ARGS", `--character must be one of: ${VALID_REPLAY_CHARACTERS.join(", ")}.`);
      }
      params.character = ch;
    }
    if (options.seed !== undefined && options.seed.length > 0) {
      const rawTokens = options.seed.flatMap((entry) => entry.split(",").map((s) => s.trim()).filter((s) => s.length > 0));
      if (rawTokens.length === 0 || rawTokens.length > MAX_ANALYZE_SEEDS) {
        throw new SpireError("BAD_ARGS", `--seed must provide between 1 and ${MAX_ANALYZE_SEEDS} seeds.`);
      }
      params.seeds = rawTokens.map((tok) => parseStrictInt(tok, "--seed", { min: 0 }));
    }
    if (options["example-limit"] !== undefined) params.exampleLimit = parseStrictInt(options["example-limit"], "--example-limit", { min: 1, max: MAX_ANALYZE_EXAMPLE_LIMIT });
    if (options["finding-id"] !== undefined) params.findingId = options["finding-id"];
    if (options["example-offset"] !== undefined) params.exampleOffset = parseStrictInt(options["example-offset"], "--example-offset", { min: 0 });
    if (options["finding-limit"] !== undefined) params.findingLimit = parseStrictInt(options["finding-limit"], "--finding-limit", { min: 1, max: MAX_ANALYZE_FINDING_LIMIT });
    if (options["finding-offset"] !== undefined) params.findingOffset = parseStrictInt(options["finding-offset"], "--finding-offset", { min: 0 });
    if (options["opportunity-limit"] !== undefined) params.opportunityLimit = parseStrictInt(options["opportunity-limit"], "--opportunity-limit", { min: 1, max: MAX_ANALYZE_OPPORTUNITY_LIMIT });
    if (options["opportunity-offset"] !== undefined) params.opportunityOffset = parseStrictInt(options["opportunity-offset"], "--opportunity-offset", { min: 0 });
    if (options["timeout-ms"] !== undefined) params.timeoutMs = parseStrictInt(options["timeout-ms"], "--timeout-ms", { min: 1, max: MAX_ANALYZE_TIMEOUT_MS });
    const ipcTimeoutMs = (params.timeoutMs ?? DEFAULT_ANALYZE_TIMEOUT_MS) + 20_000;
    captured = await captureAnalyzeEvidence({
      archiveDir,
      investigationId,
      ipcRequest: (action, p) => sendIpcRequest(paths.socketPath, action, { params: p, timeoutMs: ipcTimeoutMs }),
      params,
      label,
      expectedScope,
    });
  } else {
    throw new SpireError("BAD_ARGS", `Unsupported capture kind '${kind}'. Expected one of: compare, behavior, replay, analyze.`);
  }

  return {
    ok: true,
    schemaVersion: DAEMON_SCHEMA_VERSION,
    archiveDir,
    reference: captured.reference,
    record: captured.record,
  };
}

async function handleResearchReproduce(options, restPositionals) {
  if (restPositionals.length !== 1) {
    throw new SpireError("BAD_ARGS", `Expected ID for 'research reproduce'.\n${USAGE}`);
  }
  const id = restPositionals[0].trim();
  const archiveDir = resolveArchiveDir(options["archive-dir"]);
  const result = await reproduceComparisonOffline(archiveDir, id, {
    evidenceId: options["evidence-id"] ?? null,
  });
  return {
    schemaVersion: DAEMON_SCHEMA_VERSION,
    archiveDir,
    ...result,
  };
}

async function handleWatchesCreate(options, restPositionals) {
  if (restPositionals.length !== 2) {
    throw new SpireError("BAD_ARGS", `Expected SERIES ROUND for 'watches create'.\n${USAGE}`);
  }
  const [rawSeries, rawRound] = restPositionals;
  const seriesId = rawSeries.trim();
  if (!seriesId) throw new SpireError("BAD_ARGS", "SERIES must be a non-empty string.");
  const round = parseStrictInt(rawRound, "ROUND", { min: 1 });
  const params = { seriesId, round };
  if (options["watch-id"] !== undefined) params.watchId = options["watch-id"].trim();
  if (options["poll-interval-ms"] !== undefined) {
    params.pollIntervalMs = parseStrictInt(options["poll-interval-ms"], "--poll-interval-ms", {
      min: MIN_WATCH_POLL_INTERVAL_MS,
      max: MAX_WATCH_POLL_INTERVAL_MS,
    });
  }
  if (options["timeout-ms"] !== undefined) {
    params.timeoutMs = parseStrictInt(options["timeout-ms"], "--timeout-ms", {
      min: MIN_WATCH_TIMEOUT_MS,
      max: MAX_WATCH_TIMEOUT_MS,
    });
  }
  if (options["stall-ms"] !== undefined) {
    params.stallMs = parseStrictInt(options["stall-ms"], "--stall-ms", {
      min: 0,
      max: MAX_WATCH_TIMEOUT_MS,
    });
  }
  if (options.mode !== undefined) {
    const mode = options.mode.trim();
    if (!VALID_WATCH_MODES.includes(mode)) {
      throw new SpireError("BAD_ARGS", `--mode must be one of: ${VALID_WATCH_MODES.join(", ")}.`);
    }
    params.mode = mode;
  }
  if (options["unattended-opt-in"]) {
    params.unattendedOptIn = true;
  }
  if (options["budget-file"] !== undefined) {
    params.followUpBudget = await readJsonInputFile(options["budget-file"]);
  }
  if (options.label !== undefined) params.label = options.label.trim();

  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  return await sendIpcRequest(paths.socketPath, "watches.create", { params });
}

async function handleWatchesList(options, restPositionals) {
  if (restPositionals.length > 0) {
    throw new SpireError("BAD_ARGS", `Unexpected positional arguments for 'watches list'.\n${USAGE}`);
  }
  const params = {};
  if (options.status !== undefined) {
    const status = options.status.trim();
    if (!VALID_WATCH_STATUSES.includes(status)) {
      throw new SpireError("BAD_ARGS", `--status must be one of: ${VALID_WATCH_STATUSES.join(", ")}.`);
    }
    params.status = status;
  }
  if (options["series-id"] !== undefined) params.seriesId = options["series-id"].trim();
  if (options.limit !== undefined) {
    params.limit = parseStrictInt(options.limit, "--limit", { min: 1, max: MAX_WATCH_LIST_LIMIT });
  }
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  return await sendIpcRequest(paths.socketPath, "watches.list", { params });
}

async function handleWatchesShow(options, restPositionals) {
  if (restPositionals.length !== 1) {
    throw new SpireError("BAD_ARGS", `Expected WATCH_ID for 'watches show'.\n${USAGE}`);
  }
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  return await sendIpcRequest(paths.socketPath, "watches.show", {
    params: { watchId: restPositionals[0].trim() },
  });
}

async function handleWatchesCancel(options, restPositionals) {
  if (restPositionals.length !== 1) {
    throw new SpireError("BAD_ARGS", `Expected WATCH_ID for 'watches cancel'.\n${USAGE}`);
  }
  const params = { watchId: restPositionals[0].trim() };
  if (options.reason !== undefined) params.reason = options.reason.trim();
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  return await sendIpcRequest(paths.socketPath, "watches.cancel", { params });
}

async function handleEventsList(options, restPositionals) {
  if (restPositionals.length > 0) {
    throw new SpireError("BAD_ARGS", `Unexpected positional arguments for 'events list'.\n${USAGE}`);
  }
  const params = {};
  if (options["watch-id"] !== undefined) params.watchId = options["watch-id"].trim();
  if (options.status !== undefined) {
    const status = options.status.trim();
    if (!VALID_EVENT_STATUSES.includes(status)) {
      throw new SpireError("BAD_ARGS", `--status must be one of: ${VALID_EVENT_STATUSES.join(", ")}.`);
    }
    params.status = status;
  }
  if (options.kind !== undefined) {
    const kind = options.kind.trim();
    if (!VALID_EVENT_KINDS.includes(kind)) {
      throw new SpireError("BAD_ARGS", `--kind must be one of: ${VALID_EVENT_KINDS.join(", ")}.`);
    }
    params.kind = kind;
  }
  if (options["actionable-only"]) params.actionableOnly = true;
  if (options["pending-only"]) params.pendingOnly = true;
  if (options.limit !== undefined) {
    params.limit = parseStrictInt(options.limit, "--limit", { min: 1, max: MAX_EVENT_LIST_LIMIT });
  }
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  return await sendIpcRequest(paths.socketPath, "events.list", { params });
}

async function handleEventsDecide(options, restPositionals) {
  if (restPositionals.length !== 1) {
    throw new SpireError("BAD_ARGS", `Expected EVENT_ID for 'events decide'.\n${USAGE}`);
  }
  const eventId = restPositionals[0].trim();
  const action = options.action ? options.action.trim() : "";
  if (!VALID_DECISION_ACTIONS.includes(action)) {
    throw new SpireError("BAD_ARGS", `--action must be one of: ${VALID_DECISION_ACTIONS.join(", ")}.`);
  }
  const params = { eventId, action };
  if (options["watch-id"] !== undefined) params.watchId = options["watch-id"].trim();
  if (options.summary !== undefined) params.summary = options.summary.trim();
  if (options["consumer-id"] !== undefined) params.consumerId = options["consumer-id"].trim();
  if (options.input !== undefined) {
    params.recommendation = await readJsonInputFile(options.input);
  }
  if (options.config !== undefined) {
    params.launchConfig = await loadLaunchConfigFile(options.config);
  }
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  return await sendIpcRequest(paths.socketPath, "events.decide", {
    params,
    timeoutMs: action === "launch" ? 45_000 : undefined,
  });
}

export async function runCli(argv = process.argv.slice(2)) {
  let parsed;
  try {
    parsed = parseArgs({
      args: argv,
      allowPositionals: true,
      options: {
        config: { type: "string" },
        "state-dir": { type: "string" },
        chrome: { type: "string" },
        "request-id": { type: "string" },
        "key-file": { type: "string" },
        rounds: { type: "string" },
        "timeout-ms": { type: "string" },
        "stall-ms": { type: "string" },
        limit: { type: "string" },
        "before-round": { type: "string" },
        "from-round": { type: "string" },
        "to-round": { type: "string" },
        character: { type: "string" },
        "min-offers": { type: "string" },
        "table-limit": { type: "string" },
        "schedule-limit": { type: "string" },
        seed: { type: "string", multiple: true },
        phase: { type: "string" },
        cursor: { type: "string" },
        "window-size": { type: "string" },
        "example-limit": { type: "string" },
        "finding-id": { type: "string" },
        "example-offset": { type: "string" },
        "finding-limit": { type: "string" },
        "finding-offset": { type: "string" },
        "opportunity-limit": { type: "string" },
        "opportunity-offset": { type: "string" },
        "archive-dir": { type: "string" },
        input: { type: "string" },
        id: { type: "string" },
        title: { type: "string" },
        hypothesis: { type: "string" },
        controls: { type: "string" },
        "primary-metric": { type: "string" },
        status: { type: "string" },
        "engine-version": { type: "string" },
        "code-revision": { type: "string" },
        observation: { type: "string" },
        conclusion: { type: "string" },
        "next-question": { type: "string" },
        "evidence-id": { type: "string" },
        label: { type: "string" },
        "expected-engine-version": { type: "string" },
        "expected-room": { type: "string" },
        "expected-admin": { type: "string" },
        "watch-id": { type: "string" },
        "poll-interval-ms": { type: "string" },
        mode: { type: "string" },
        "unattended-opt-in": { type: "boolean", default: false },
        "budget-file": { type: "string" },
        "series-id": { type: "string" },
        reason: { type: "string" },
        kind: { type: "string" },
        "actionable-only": { type: "boolean", default: false },
        "pending-only": { type: "boolean", default: false },
        action: { type: "string" },
        summary: { type: "string" },
        "consumer-id": { type: "string" },
        "enable-controller": { type: "boolean", default: false },
        json: { type: "boolean", default: false },
      },
    });
  } catch (error) {
    const jsonMode = argv.includes("--json");
    printResult(buildErrorResponse("BAD_ARGS", error.message), jsonMode);
    return 1;
  }

  const { positionals, values } = parsed;
  const jsonMode = Boolean(values.json);
  const [group, command, ...rest] = positionals;

  try {
    let result;
    let commandKey = null;
    if (group === "swarm" && ["start", "provision-controller", "status", "reconnect", "stop"].includes(command)) {
      if (rest.length > 0) {
        throw new SpireError("BAD_ARGS", `Unexpected positional arguments.\n${USAGE}`);
      }
      if (values.limit !== undefined || values["before-round"] !== undefined || values["schedule-limit"] !== undefined ||
          values.seed !== undefined || values["request-id"] !== undefined || values.rounds !== undefined ||
          (command !== "provision-controller" && values["key-file"] !== undefined)) {
        throw new SpireError("BAD_ARGS", `Unsupported option for 'swarm ${command}'.\n${USAGE}`);
      }
      if (command === "start") result = await handleStart(values);
      else if (command === "provision-controller") {
        commandKey = "swarm.provision-controller";
        result = await handleProvisionController(values);
      } else if (command === "status") result = await handleStatus(values);
      else if (command === "reconnect") result = await handleReconnect(values);
      else if (command === "stop") result = await handleStop(values);
    } else if (group === "experiments" && command === "list") {
      if (values.config || values.chrome || values["before-round"] !== undefined || values["schedule-limit"] !== undefined ||
          values.seed !== undefined || values["request-id"] !== undefined || values["key-file"] !== undefined) {
        throw new SpireError("BAD_ARGS", `Unsupported option for 'experiments list'.\n${USAGE}`);
      }
      commandKey = "experiments.list";
      result = await handleExperimentsList(values, rest);
    } else if (group === "experiments" && command === "show") {
      if (values.config || values.chrome || values["schedule-limit"] !== undefined || values.seed !== undefined ||
          values["request-id"] !== undefined || values["key-file"] !== undefined ||
          values["from-round"] !== undefined || values["to-round"] !== undefined ||
          values.character !== undefined || values["min-offers"] !== undefined || values["table-limit"] !== undefined) {
        throw new SpireError("BAD_ARGS", `Unsupported option for 'experiments show'.\n${USAGE}`);
      }
      commandKey = "experiments.show";
      result = await handleExperimentsShow(values, rest);
    } else if (group === "experiments" && command === "behavior") {
      if (values.config || values.chrome || values.limit !== undefined || values["before-round"] !== undefined ||
          values["schedule-limit"] !== undefined || values.seed !== undefined || values["request-id"] !== undefined ||
          values["key-file"] !== undefined || values.rounds !== undefined || values["stall-ms"] !== undefined) {
        throw new SpireError("BAD_ARGS", `Unsupported option for 'experiments behavior'.\n${USAGE}`);
      }
      commandKey = "experiments.behavior";
      result = await handleExperimentsBehavior(values, rest);
    } else if (group === "experiments" && command === "preview") {
      if (values.chrome || values.limit !== undefined || values["before-round"] !== undefined || values.seed !== undefined ||
          values["request-id"] !== undefined || values["key-file"] !== undefined) {
        throw new SpireError("BAD_ARGS", `Unsupported option for 'experiments preview'.\n${USAGE}`);
      }
      commandKey = "experiments.preview";
      result = await handleExperimentsPreview(values, rest);
    } else if (group === "experiments" && command === "launch") {
      if (values.chrome || values.limit !== undefined || values["before-round"] !== undefined || values["schedule-limit"] !== undefined ||
          values.seed !== undefined || values["key-file"] !== undefined || values.rounds !== undefined) {
        throw new SpireError("BAD_ARGS", `Unsupported option for 'experiments launch'.\n${USAGE}`);
      }
      commandKey = "experiments.launch";
      result = await handleExperimentsLaunch(values, rest);
    } else if (group === "experiments" && command === "extend") {
      if (values.config || values.chrome || values.limit !== undefined || values["before-round"] !== undefined ||
          values["schedule-limit"] !== undefined || values.seed !== undefined || values["key-file"] !== undefined) {
        throw new SpireError("BAD_ARGS", `Unsupported option for 'experiments extend'.\n${USAGE}`);
      }
      commandKey = "experiments.extend";
      result = await handleExperimentsExtend(values, rest);
    } else if (group === "experiments" && (command === "pause" || command === "resume")) {
      if (values.config || values.chrome || values.limit !== undefined || values["before-round"] !== undefined ||
          values["schedule-limit"] !== undefined || values.seed !== undefined || values["key-file"] !== undefined ||
          values.rounds !== undefined) {
        throw new SpireError("BAD_ARGS", `Unsupported option for 'experiments ${command}'.\n${USAGE}`);
      }
      commandKey = `experiments.${command}`;
      result = await handleExperimentsPauseOrResume(commandKey, values, rest);
    } else if (group === "rounds" && command === "compare") {
      if (values.config || values.chrome || values.limit !== undefined || values["before-round"] !== undefined ||
          values["schedule-limit"] !== undefined || values["request-id"] !== undefined || values["key-file"] !== undefined ||
          values.rounds !== undefined || values["timeout-ms"] !== undefined || values["stall-ms"] !== undefined ||
          values.phase !== undefined || values.cursor !== undefined || values["window-size"] !== undefined ||
          values["example-limit"] !== undefined) {
        throw new SpireError("BAD_ARGS", `Unsupported option for 'rounds compare'.\n${USAGE}`);
      }
      commandKey = "rounds.compare";
      result = await handleRoundsCompare(values, rest);
    } else if (group === "rounds" && command === "replay") {
      if (values.config || values.chrome || values.limit !== undefined || values["before-round"] !== undefined ||
          values["schedule-limit"] !== undefined || values["request-id"] !== undefined || values["key-file"] !== undefined ||
          values.rounds !== undefined || values["stall-ms"] !== undefined || values["from-round"] !== undefined ||
          values["to-round"] !== undefined || values.character !== undefined || values["min-offers"] !== undefined ||
          values["table-limit"] !== undefined || values["example-limit"] !== undefined) {
        throw new SpireError("BAD_ARGS", `Unsupported option for 'rounds replay'.\n${USAGE}`);
      }
      commandKey = "rounds.replay";
      result = await handleRoundsReplay(values, rest);
    } else if (group === "rounds" && command === "analyze") {
      if (values.config || values.chrome || values["before-round"] !== undefined ||
          values["schedule-limit"] !== undefined || values["request-id"] !== undefined || values["key-file"] !== undefined ||
          values.rounds !== undefined || values["stall-ms"] !== undefined || values["from-round"] !== undefined ||
          values["to-round"] !== undefined || values["min-offers"] !== undefined || values["table-limit"] !== undefined ||
          values.phase !== undefined || values.cursor !== undefined || values["window-size"] !== undefined) {
        throw new SpireError("BAD_ARGS", `Unsupported option for 'rounds analyze'.\n${USAGE}`);
      }
      commandKey = "rounds.analyze";
      result = await handleRoundsAnalyze(values, rest);
    } else if (group === "rounds" && command === "wait") {
      if (values.config || values.chrome || values.limit !== undefined || values["before-round"] !== undefined ||
          values["schedule-limit"] !== undefined || values["request-id"] !== undefined || values["key-file"] !== undefined ||
          values.rounds !== undefined || values.seed !== undefined) {
        throw new SpireError("BAD_ARGS", `Unsupported option for 'rounds wait'.\n${USAGE}`);
      }
      commandKey = "rounds.wait";
      result = await handleRoundsWait(values, rest);
    } else if (group === "research" && command === "create") {
      commandKey = "research.create";
      result = await handleResearchCreate(values, rest);
    } else if (group === "research" && command === "update") {
      commandKey = "research.update";
      result = await handleResearchUpdate(values, rest);
    } else if (group === "research" && command === "list") {
      commandKey = "research.list";
      result = await handleResearchList(values, rest);
    } else if (group === "research" && command === "show") {
      commandKey = "research.show";
      result = await handleResearchShow(values, rest);
    } else if (group === "research" && command === "capture") {
      commandKey = "research.capture";
      result = await handleResearchCapture(values, rest);
    } else if (group === "research" && command === "reproduce") {
      commandKey = "research.reproduce";
      result = await handleResearchReproduce(values, rest);
    } else if (group === "watches" && command === "create") {
      commandKey = "watches.create";
      result = await handleWatchesCreate(values, rest);
    } else if (group === "watches" && command === "list") {
      commandKey = "watches.list";
      result = await handleWatchesList(values, rest);
    } else if (group === "watches" && command === "show") {
      commandKey = "watches.show";
      result = await handleWatchesShow(values, rest);
    } else if (group === "watches" && command === "cancel") {
      commandKey = "watches.cancel";
      result = await handleWatchesCancel(values, rest);
    } else if (group === "events" && command === "list") {
      commandKey = "events.list";
      result = await handleEventsList(values, rest);
    } else if (group === "events" && command === "decide") {
      commandKey = "events.decide";
      result = await handleEventsDecide(values, rest);
    } else if (group === "mcp" && command === "serve") {
      if (rest.length > 0) {
        throw new SpireError("BAD_ARGS", `Unexpected positional arguments for 'mcp serve'.\n${USAGE}`);
      }
      await runMcpStdioServer({
        stateDir: values["state-dir"] ?? null,
        archiveDir: values["archive-dir"] ?? null,
        enableController: Boolean(values["enable-controller"]),
      });
      return 0;
    } else {
      throw new SpireError("BAD_ARGS", USAGE);
    }

    printResult(result, jsonMode, commandKey);
    return result?.ok ? 0 : 1;
  } catch (error) {
    const code = error instanceof SpireError ? error.code : "INTERNAL_ERROR";
    const message = error?.message ?? "Command failed.";
    const details = error instanceof SpireError ? error.details : undefined;
    printResult(buildErrorResponse(code, message, {}, details), jsonMode);
    return 1;
  }
}
