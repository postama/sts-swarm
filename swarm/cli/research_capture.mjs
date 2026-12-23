import { isDeepStrictEqual } from "node:util";
import {
  completedEvaluation,
  compatibleEvaluations,
  pairedEvaluationReport,
} from "../ui/src/evaluation_pairs.js";
import { MAX_COMPARE_INPUTS_LIMIT } from "../ui/src/observer_reports.js";
import { SpireError } from "./config.mjs";
import {
  attachImmutableEvidence,
  readEvidence,
  readInvestigation,
} from "./research_store.mjs";

const HEX64_RE = /^[0-9a-f]{64}$/;

export function normalizeObservedScope(rawScope) {
  if (!rawScope || typeof rawScope !== "object" || Array.isArray(rawScope)) {
    throw new SpireError("SCOPE_MISMATCH", "Daemon report is missing observed scope metadata.");
  }
  const origin = typeof rawScope.origin === "string" && rawScope.origin.trim() ? rawScope.origin.trim() : null;
  const room = typeof rawScope.room === "string" && rawScope.room.trim() ? rawScope.room.trim() : null;
  const admin = typeof rawScope.admin === "string" && HEX64_RE.test(rawScope.admin.trim()) ? rawScope.admin.trim() : null;
  const engineVersion = typeof rawScope.engineVersion === "string" && HEX64_RE.test(rawScope.engineVersion.trim())
    ? rawScope.engineVersion.trim()
    : null;
  const expectedEngineVersion = typeof rawScope.expectedEngineVersion === "string" && HEX64_RE.test(rawScope.expectedEngineVersion.trim())
    ? rawScope.expectedEngineVersion.trim()
    : null;

  if (!room || !admin || !engineVersion) {
    throw new SpireError(
      "SCOPE_MISMATCH",
      "Daemon report scope must include room, 64-hex admin public key, and 64-hex engineVersion.",
    );
  }
  if (expectedEngineVersion && expectedEngineVersion !== engineVersion) {
    throw new SpireError(
      "SCOPE_MISMATCH",
      `Observed engineVersion (${engineVersion.slice(0, 12)}) does not match daemon expectedEngineVersion (${expectedEngineVersion.slice(0, 12)}).`,
    );
  }
  return { origin, room, admin, engineVersion };
}

export function assertScopeMatches(observedScope, expectedScope, context = "capture") {
  if (!expectedScope) return;
  const fields = ["origin", "room", "admin", "engineVersion"];
  const mismatches = [];
  for (const field of fields) {
    if (expectedScope[field] !== undefined && expectedScope[field] !== null) {
      if (observedScope[field] !== expectedScope[field]) {
        mismatches.push({
          field,
          expected: expectedScope[field],
          observed: observedScope[field],
        });
      }
    }
  }
  if (mismatches.length > 0) {
    throw new SpireError(
      "SCOPE_MISMATCH",
      `Observed ${context} scope does not match expected scope (${mismatches.map((m) => m.field).join(", ")}).`,
      { mismatches, expectedScope, observedScope },
    );
  }
}

function sameObservedScope(a, b) {
  return Boolean(
    a && b &&
    a.origin === b.origin &&
    a.room === b.room &&
    a.admin === b.admin &&
    a.engineVersion === b.engineVersion,
  );
}

function assertDaemonReportOk(response, action) {
  if (!response || typeof response !== "object") {
    throw new SpireError("IPC_ERROR", `Daemon returned an empty response for '${action}'.`);
  }
  if (!response.ok) {
    throw new SpireError(
      response.error?.code ?? "QUERY_FAILED",
      response.error?.message ?? `Daemon query '${action}' failed.`,
      response.error?.details,
    );
  }
  return response;
}

function mergeExpectedScope(recordScope, explicitScope) {
  if (!recordScope && !explicitScope) return null;
  const merged = { ...(recordScope ?? {}) };
  if (explicitScope) {
    for (const [key, value] of Object.entries(explicitScope)) {
      if (value === undefined || value === null) continue;
      if (merged[key] !== undefined && merged[key] !== null && merged[key] !== value) {
        throw new SpireError(
          "SCOPE_MISMATCH",
          `Explicit capture scope '${key}' conflicts with investigation expectedScope.`,
          { field: key, recordExpected: merged[key], explicitExpected: value },
        );
      }
      merged[key] = value;
    }
  }
  return Object.keys(merged).length > 0 ? merged : null;
}

export function verifyRecomputedComparison({ savedReport, recomputationInputs, scope }) {
  if (!savedReport || typeof savedReport !== "object") {
    throw new SpireError("ARCHIVE_CORRUPT", "Captured comparison evidence is missing saved report.");
  }
  if (!recomputationInputs || typeof recomputationInputs !== "object") {
    throw new SpireError("ARCHIVE_INCOMPLETE", "Captured comparison evidence is missing recomputation inputs.");
  }
  const { manifests, baselineResults, comparisonResults } = recomputationInputs;
  if (!manifests?.baseline || !manifests?.comparison) {
    throw new SpireError("ARCHIVE_INCOMPLETE", "Captured comparison evidence is missing signed evaluation manifests.");
  }
  if (!Array.isArray(baselineResults) || !Array.isArray(comparisonResults)) {
    throw new SpireError("ARCHIVE_INCOMPLETE", "Captured comparison evidence is missing chunk result arrays.");
  }

  const baseEngine = manifests.baseline.engine_version;
  const compEngine = manifests.comparison.engine_version;
  if (scope?.engineVersion && (baseEngine !== scope.engineVersion || compEngine !== scope.engineVersion)) {
    throw new SpireError(
      "SCOPE_MISMATCH",
      "Captured evaluation manifest engine_version does not match archived evidence scope.",
      { scopeEngineVersion: scope.engineVersion, baselineEngineVersion: baseEngine, comparisonEngineVersion: compEngine },
    );
  }

  const baselineEntry = { manifest: manifests.baseline, results: baselineResults };
  const comparisonEntry = { manifest: manifests.comparison, results: comparisonResults };
  if (!completedEvaluation(baselineEntry) || !completedEvaluation(comparisonEntry)) {
    throw new SpireError(
      "ARCHIVE_INCOMPLETE",
      "Captured comparison inputs do not form completed evaluation entries for pairedEvaluationReport.",
    );
  }
  if (!compatibleEvaluations(baselineEntry, comparisonEntry)) {
    throw new SpireError(
      "ARCHIVE_CORRUPT",
      "Captured evaluation manifests are incompatible under compatibleEvaluations.",
    );
  }

  const recomputed = pairedEvaluationReport(baselineEntry, comparisonEntry);
  const mismatches = [];

  if (savedReport.panel !== recomputed.panel) {
    mismatches.push({ field: "panel", saved: savedReport.panel, recomputed: recomputed.panel });
  }
  if (savedReport.direction !== "comparison_minus_baseline") {
    mismatches.push({ field: "direction", saved: savedReport.direction, recomputed: "comparison_minus_baseline" });
  }
  if (!isDeepStrictEqual(savedReport.method, recomputed.method)) {
    mismatches.push({ field: "method" });
  }
  if (!isDeepStrictEqual(savedReport.overall, recomputed.overall)) {
    mismatches.push({ field: "overall", saved: savedReport.overall, recomputed: recomputed.overall });
  }
  if (!isDeepStrictEqual(savedReport.byCharacter, recomputed.byCharacter)) {
    mismatches.push({ field: "byCharacter" });
  }
  if (!isDeepStrictEqual(savedReport.metrics, recomputed.metrics)) {
    mismatches.push({ field: "metrics" });
  }
  if (!isDeepStrictEqual(savedReport.distribution, recomputed.distribution)) {
    mismatches.push({ field: "distribution" });
  }
  if (savedReport.totalMatchedRows !== recomputed.rows.length) {
    mismatches.push({
      field: "totalMatchedRows",
      saved: savedReport.totalMatchedRows,
      recomputed: recomputed.rows.length,
    });
  }
  if (savedReport.seedLookup) {
    const reqSeed = savedReport.seedLookup.requestedSeed;
    const matchedRow = recomputed.rows.find((row) => row.seed === reqSeed) ?? null;
    if (Boolean(matchedRow) !== Boolean(savedReport.seedLookup.matched) || !isDeepStrictEqual(matchedRow, savedReport.seedLookup.row)) {
      mismatches.push({ field: "seedLookup", requestedSeed: reqSeed });
    }
  }

  if (mismatches.length > 0) {
    throw new SpireError(
      "REPRODUCTION_MISMATCH",
      `Offline recomputation disagreed with saved paired comparison on: ${mismatches.map((m) => m.field).join(", ")}.`,
      { mismatches },
    );
  }

  return {
    verified: true,
    recomputed,
    mismatches: [],
  };
}

export async function captureCompareEvidence({
  archiveDir,
  investigationId,
  ipcRequest,
  params,
  label = null,
  expectedScope = null,
  now = () => Date.now(),
}) {
  const { record } = await readInvestigation(archiveDir, investigationId, { verifyEvidenceFiles: true });
  const requiredScope = mergeExpectedScope(record.expectedScope, expectedScope);

  const compareResponse = assertDaemonReportOk(
    await ipcRequest("rounds.compare", params),
    "rounds.compare",
  );
  const observedScope = normalizeObservedScope(compareResponse.scope);
  assertScopeMatches(observedScope, requiredScope, "rounds.compare");

  const baseManifest = compareResponse.manifests?.baseline;
  const compManifest = compareResponse.manifests?.comparison;
  if (!baseManifest || !compManifest) {
    throw new SpireError("IPC_ERROR", "rounds.compare response is missing evaluation manifests.");
  }
  if (baseManifest.engine_version !== observedScope.engineVersion || compManifest.engine_version !== observedScope.engineVersion) {
    throw new SpireError(
      "SCOPE_MISMATCH",
      "Evaluation manifest engine_version does not match observed daemon scope.",
    );
  }

  // Fetch bounded comparison inputs in pages and verify every page belongs to the same observation.
  const baselineResults = [];
  const comparisonResults = [];
  let observationFingerprint = null;
  let offset = 0;
  let pageCount = 0;

  while (true) {
    const pageResponse = assertDaemonReportOk(
      await ipcRequest("rounds.compare_inputs", {
        seriesId: params.seriesId,
        baselineRound: params.baselineRound,
        comparisonRound: params.comparisonRound,
        offset,
        limit: MAX_COMPARE_INPUTS_LIMIT,
      }),
      "rounds.compare_inputs",
    );
    const pageScope = normalizeObservedScope(pageResponse.scope);
    if (!sameObservedScope(observedScope, pageScope)) {
      throw new SpireError(
        "MIXED_OBSERVATION",
        "Daemon scope changed while paging rounds.compare_inputs; capture aborted.",
      );
    }
    if (
      pageResponse.manifests?.baseline?.id !== baseManifest.id ||
      pageResponse.manifests?.baseline?.signature !== baseManifest.signature ||
      pageResponse.manifests?.comparison?.id !== compManifest.id ||
      pageResponse.manifests?.comparison?.signature !== compManifest.signature
    ) {
      throw new SpireError(
        "MIXED_OBSERVATION",
        "Evaluation manifests changed between rounds.compare and rounds.compare_inputs; capture aborted.",
      );
    }
    if (typeof pageResponse.observationFingerprint !== "string" || !HEX64_RE.test(pageResponse.observationFingerprint)) {
      throw new SpireError("IPC_ERROR", "rounds.compare_inputs response is missing a valid observationFingerprint.");
    }
    if (observationFingerprint === null) {
      observationFingerprint = pageResponse.observationFingerprint;
    } else if (pageResponse.observationFingerprint !== observationFingerprint) {
      throw new SpireError(
        "MIXED_OBSERVATION",
        "Replica observation changed across rounds.compare_inputs pages; capture aborted.",
      );
    }

    baselineResults.push(...(pageResponse.baselineResults ?? []));
    comparisonResults.push(...(pageResponse.comparisonResults ?? []));
    pageCount += 1;

    if (!pageResponse.pagination?.hasMore) break;
    const nextOffset = pageResponse.pagination.nextOffset;
    if (!Number.isInteger(nextOffset) || nextOffset <= offset) {
      throw new SpireError("IPC_ERROR", "rounds.compare_inputs returned non-advancing pagination.");
    }
    offset = nextOffset;
  }

  const recomputationInputs = {
    version: 1,
    observationFingerprint,
    pagesFetched: pageCount,
    manifests: {
      baseline: baseManifest,
      comparison: compManifest,
    },
    baselineResults,
    comparisonResults,
  };

  // Verify offline recomputability before archiving so we never store an un-recomputable comparison.
  verifyRecomputedComparison({
    savedReport: compareResponse,
    recomputationInputs,
    scope: observedScope,
  });

  const modelRevisions = [baseManifest.model_revision, compManifest.model_revision].filter(
    (rev) => typeof rev === "string" && HEX64_RE.test(rev),
  );
  const capturedAt = now();

  return await attachImmutableEvidence(archiveDir, investigationId, {
    kind: "compare",
    label,
    capturedAt,
    observedAt: compareResponse.observedAt ?? null,
    scope: observedScope,
    selection: {
      command: "rounds.compare",
      params: { ...params },
    },
    preservation: {
      status: "preserved",
      preservedArtifacts: [
        "paired_comparison_report",
        "signed_evaluation_manifests",
        "bounded_chunk_result_summaries",
      ],
      unavailableRecordings: [],
      liveReplayDependencies: [],
    },
    summary: {
      seriesId: compareResponse.seriesId,
      panel: compareResponse.panel,
      baselineRound: compareResponse.baseline.round,
      comparisonRound: compareResponse.comparison.round,
      baselineManifestId: baseManifest.id,
      comparisonManifestId: compManifest.id,
      modelRevisions,
      matchedPairs: compareResponse.overall.pairs,
      meanDelta: compareResponse.overall.meanDelta,
      caps: compareResponse.overall.caps,
      observationFingerprint,
    },
    payload: {
      report: compareResponse,
      recomputationInputs,
    },
    linkedSeriesAdditions: [
      {
        seriesId: compareResponse.seriesId,
        rounds: [compareResponse.baseline.round, compareResponse.comparison.round],
        modelRevisions,
      },
    ],
  });
}

export async function captureBehaviorEvidence({
  archiveDir,
  investigationId,
  ipcRequest,
  params,
  label = null,
  expectedScope = null,
  now = () => Date.now(),
}) {
  const { record } = await readInvestigation(archiveDir, investigationId, { verifyEvidenceFiles: true });
  const requiredScope = mergeExpectedScope(record.expectedScope, expectedScope);

  const response = assertDaemonReportOk(
    await ipcRequest("experiments.behavior", params),
    "experiments.behavior",
  );
  const observedScope = normalizeObservedScope(response.scope);
  assertScopeMatches(observedScope, requiredScope, "experiments.behavior");

  const cov = response.behaviorCoverage ?? {};
  const unavailableRounds = [
    ...(cov.unavailableRollupRounds ?? []).map((round) => ({ round, status: "unavailable_rollup" })),
    ...(cov.invalidRollupRounds ?? []).map((round) => ({ round, status: "invalid_rollup" })),
    ...(cov.missingRollupDigestRounds ?? []).map((round) => ({ round, status: "missing_rollup_digest" })),
    ...(cov.missingTrainingReportRounds ?? []).map((round) => ({ round, status: "missing_training_report" })),
  ];

  const loadedCount = cov.loadedRollupRoundCount ?? 0;
  const requestedCount = cov.requestedRoundCount ?? 0;
  let preservationStatus = "preserved";
  if (loadedCount === 0 && (response.mix?.runs ?? 0) === 0) {
    preservationStatus = "unavailable";
  } else if (unavailableRounds.length > 0 || loadedCount < requestedCount) {
    preservationStatus = "partial";
  }

  const roundsObserved = (response.rounds ?? []).map((r) => r.round).filter((r) => Number.isInteger(r) && r >= 1);
  const capturedAt = now();

  return await attachImmutableEvidence(archiveDir, investigationId, {
    kind: "behavior",
    label,
    capturedAt,
    observedAt: response.observedAt ?? null,
    scope: observedScope,
    selection: {
      command: "experiments.behavior",
      params: { ...params },
    },
    preservation: {
      status: preservationStatus,
      preservedArtifacts: [
        "training_behavior_report",
        "per_round_metrics",
        "early_late_windows",
        "bounded_behavior_tables",
      ],
      unavailableRecordings: unavailableRounds,
      liveReplayDependencies: [
        "Only the bounded training behavior report and tables for the requested round range are preserved; full unaggregated rollup blobs and other round pages are not archived.",
      ],
    },
    summary: {
      seriesId: response.seriesId,
      label: response.label ?? null,
      character: response.character ?? "all",
      fromRound: response.filters?.fromRound ?? null,
      toRound: response.filters?.toRound ?? null,
      loadedRollupRoundCount: loadedCount,
      requestedRoundCount: requestedCount,
      runs: response.mix?.runs ?? 0,
      modelRevisions: [],
    },
    payload: {
      report: response,
    },
    linkedSeriesAdditions: [
      {
        seriesId: response.seriesId,
        rounds: roundsObserved,
        label: response.label ?? null,
      },
    ],
  });
}

export async function captureReplayEvidence({
  archiveDir,
  investigationId,
  ipcRequest,
  params,
  label = null,
  expectedScope = null,
  now = () => Date.now(),
}) {
  const { record } = await readInvestigation(archiveDir, investigationId, { verifyEvidenceFiles: true });
  const requiredScope = mergeExpectedScope(record.expectedScope, expectedScope);

  const response = assertDaemonReportOk(
    await ipcRequest("rounds.replay", params),
    "rounds.replay",
  );
  const observedScope = normalizeObservedScope(response.scope);
  assertScopeMatches(observedScope, requiredScope, "rounds.replay");

  if (response.engineVersion && response.engineVersion !== observedScope.engineVersion) {
    throw new SpireError(
      "SCOPE_MISMATCH",
      `Replay report engineVersion (${response.engineVersion.slice(0, 12)}) does not match daemon scope (${observedScope.engineVersion.slice(0, 12)}).`,
    );
  }

  const available = response.evidenceStatus === "available" && Boolean(response.window);
  const preservation = available
    ? {
      status: "preserved",
      preservedArtifacts: ["run_summary", "recorded_decision_window"],
      unavailableRecordings: [],
      liveReplayDependencies: [
        `Preserved decision window covers cursors ${response.window.cursor}..${response.window.cursor + Math.max(0, response.window.returned - 1)} of ${response.window.totalSteps} total steps. Additional cursor pages and full replay reconstruction depend on live cache and pinned playback assets and are not guaranteed after cache pruning or an engine change.`,
      ],
    }
    : {
      status: "unavailable",
      preservedArtifacts: ["run_summary"],
      unavailableRecordings: [
        {
          seriesId: response.seriesId,
          round: response.round,
          phase: response.phase,
          seed: response.seed,
          manifestId: response.manifestId,
          chunkIndex: response.chunkIndex,
          digest: response.digest,
          status: response.evidenceStatus,
          reason: response.evidenceReason,
        },
      ],
      liveReplayDependencies: [
        "Recording was unavailable at capture time; only the run summary and unavailability reason are preserved.",
      ],
    };

  const modelRevisions = typeof response.modelRevision === "string" && HEX64_RE.test(response.modelRevision)
    ? [response.modelRevision]
    : [];
  const capturedAt = now();

  return await attachImmutableEvidence(archiveDir, investigationId, {
    kind: "replay",
    label,
    capturedAt,
    observedAt: response.observedAt ?? null,
    scope: observedScope,
    selection: {
      command: "rounds.replay",
      params: { ...params },
    },
    preservation,
    summary: {
      seriesId: response.seriesId,
      round: response.round,
      phase: response.phase,
      seed: response.seed,
      manifestId: response.manifestId,
      chunkIndex: response.chunkIndex,
      digest: response.digest,
      character: response.character,
      outcome: response.outcome,
      floors: response.floors,
      capped: Boolean(response.capped),
      evidenceStatus: response.evidenceStatus,
      cursor: response.window?.cursor ?? params.cursor ?? 0,
      returnedSteps: response.window?.returned ?? 0,
      totalSteps: response.window?.totalSteps ?? null,
      modelRevisions,
    },
    payload: {
      report: response,
    },
    linkedSeriesAdditions: [
      {
        seriesId: response.seriesId,
        rounds: [response.round],
        modelRevisions,
      },
    ],
  });
}

export async function captureAnalyzeEvidence({
  archiveDir,
  investigationId,
  ipcRequest,
  params,
  label = null,
  expectedScope = null,
  now = () => Date.now(),
}) {
  const { record } = await readInvestigation(archiveDir, investigationId, { verifyEvidenceFiles: true });
  const requiredScope = mergeExpectedScope(record.expectedScope, expectedScope);

  const response = assertDaemonReportOk(
    await ipcRequest("rounds.analyze", params),
    "rounds.analyze",
  );
  const observedScope = normalizeObservedScope(response.scope);
  assertScopeMatches(observedScope, requiredScope, "rounds.analyze");

  const baseManifest = response.manifests?.baseline;
  const compManifest = response.manifests?.comparison;
  if (
    (baseManifest?.engine_version && baseManifest.engine_version !== observedScope.engineVersion) ||
    (compManifest?.engine_version && compManifest.engine_version !== observedScope.engineVersion)
  ) {
    throw new SpireError(
      "SCOPE_MISMATCH",
      "Analysis manifest engine_version does not match observed daemon scope.",
    );
  }

  const cov = response.replayCoverage ?? {};
  const unavailableRecordings = (response.selectedPairDetails ?? [])
    .filter((row) => row.status !== "analyzed")
    .map((row) => ({
      seed: row.seed,
      character: row.character,
      status: row.status,
      reason: row.reason ?? null,
      baselineDigest: row.baselineDigest ?? null,
      comparisonDigest: row.comparisonDigest ?? null,
    }));

  const analyzedPairs = cov.analyzedPairs ?? 0;
  const requestedPairs = cov.requestedPairs ?? 0;
  let preservationStatus = "preserved";
  if (analyzedPairs === 0) preservationStatus = "unavailable";
  else if (analyzedPairs < requestedPairs || response.responseBounds?.truncatedByByteBudget) {
    preservationStatus = "partial";
  }

  const modelRevisions = [baseManifest?.model_revision, compManifest?.model_revision].filter(
    (rev) => typeof rev === "string" && HEX64_RE.test(rev),
  );
  const capturedAt = now();

  return await attachImmutableEvidence(archiveDir, investigationId, {
    kind: "analyze",
    label,
    capturedAt,
    observedAt: response.observedAt ?? null,
    scope: observedScope,
    selection: {
      command: "rounds.analyze",
      params: { ...params },
    },
    preservation: {
      status: preservationStatus,
      preservedArtifacts: [
        "aggregate_comparison",
        "selected_pair_details",
        "replay_coverage",
        "bounded_opportunities",
        "bounded_findings",
      ],
      unavailableRecordings,
      liveReplayDependencies: [
        "Preserved findings and bounded examples remain readable offline, but reopening replayRefs cursors or uncaptured finding/opportunity pages requires live recordings and pinned playback assets and is not preserved across cache pruning or engine changes.",
      ],
    },
    summary: {
      seriesId: response.seriesId,
      baselineRound: response.baseline?.round ?? params.baselineRound,
      comparisonRound: response.comparison?.round ?? params.comparisonRound,
      requestedPairs,
      analyzedPairs,
      findingsReturned: response.findings?.length ?? 0,
      findingsTotal: response.findingsPagination?.total ?? response.findings?.length ?? 0,
      opportunitiesReturned: response.opportunities?.length ?? 0,
      opportunitiesTotal: response.opportunitiesPagination?.total ?? response.opportunities?.length ?? 0,
      modelRevisions,
    },
    payload: {
      report: response,
    },
    linkedSeriesAdditions: [
      {
        seriesId: response.seriesId,
        rounds: [params.baselineRound, params.comparisonRound],
        modelRevisions,
      },
    ],
  });
}

export async function reproduceComparisonOffline(archiveDir, investigationId, { evidenceId = null } = {}) {
  const { record } = await readInvestigation(archiveDir, investigationId, { verifyEvidenceFiles: true });
  const compareRefs = record.evidence.filter((e) => e.kind === "compare");
  let targetId = evidenceId;
  if (!targetId) {
    if (compareRefs.length === 0) {
      throw new SpireError(
        "EVIDENCE_NOT_FOUND",
        `Investigation '${record.id}' has no captured 'compare' evidence to reproduce.`,
      );
    }
    if (compareRefs.length > 1) {
      throw new SpireError(
        "BAD_ARGS",
        `Investigation '${record.id}' has ${compareRefs.length} captured comparisons; pass --evidence-id to select one.`,
        { availableCompareEvidenceIds: compareRefs.map((e) => e.evidenceId) },
      );
    }
    targetId = compareRefs[0].evidenceId;
  }

  const { reference, evidence } = await readEvidence(archiveDir, record.id, targetId);
  if (evidence.kind !== "compare") {
    throw new SpireError(
      "BAD_ARGS",
      `Evidence '${targetId}' has kind '${evidence.kind}'; only 'compare' evidence supports offline paired recomputation.`,
    );
  }

  const savedReport = evidence.payload?.report;
  const recomputationInputs = evidence.payload?.recomputationInputs;
  const { recomputed } = verifyRecomputedComparison({
    savedReport,
    recomputationInputs,
    scope: evidence.scope,
  });

  return {
    ok: true,
    offline: true,
    verified: true,
    investigationId: record.id,
    evidenceId: reference.evidenceId,
    sha256: reference.sha256,
    capturedAt: evidence.capturedAt,
    observedAt: evidence.observedAt,
    scope: evidence.scope,
    observationFingerprint: recomputationInputs.observationFingerprint ?? null,
    seriesId: savedReport.seriesId,
    panel: recomputed.panel,
    direction: "comparison_minus_baseline",
    baseline: savedReport.baseline,
    comparison: savedReport.comparison,
    method: recomputed.method,
    matchedPairs: recomputed.rows.length,
    overall: recomputed.overall,
    byCharacter: recomputed.byCharacter,
    metrics: recomputed.metrics,
    distribution: recomputed.distribution,
    mismatches: [],
  };
}
