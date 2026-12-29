import {
  buildExperimentBehaviorReport,
  fetchBehaviorRollups,
  planBehaviorScope,
} from "./behavior_report.js";
import {
  executeRoundReplay,
  executeRoundsAnalyze,
} from "./replay_report.js";
import {
  buildExperimentShowReport,
  buildExperimentsListReport,
  buildRoundsCompareInputsReport,
  buildRoundsCompareReport,
} from "./observer_reports.js";
import { validateOperationParams } from "./operation_rules.js";

function plainCopy(value) {
  return JSON.parse(JSON.stringify(value));
}

const hex64 = /^[0-9a-f]{64}$/;

export function createReadOnlyQueries({
  requireInitializedSnapshot,
  loadAnalytics: loadAnalyticsImpl,
  replayAvailability,
  inspect,
  previewLaunch,
  schemaVersion,
  sanitizeMessage = (message) => message,
  projectPreviewError = null,
  signal,
  now,
  roundProgress,
  startRoundWatch: startRoundWatchImpl,
  cancelRoundWatch: cancelRoundWatchImpl,
}) {
  function replica() {
    const { snap, observedAt } = requireInitializedSnapshot();
    return plainCopy({
      schemaVersion,
      observedAt,
      room: snap.room,
      publicKey: snap.publicKey ?? null,
      engineVersion: snap.engineVersion ?? null,
      connection: {
        relayAdmitted: Boolean(snap.joined), admissionRejected: Boolean(snap.locked),
        readyPeerCount: snap.connected ?? 0, applyingSync: Boolean(snap.applyingSync),
        receivedSyncBatches: snap.sync?.receivedBatches ?? 0, lastSyncBatchAt: snap.sync?.lastBatchAt ?? null,
      },
      experiments: (snap.experiments ?? []).map(({ manifest, lifecycle, results, training, leaseCount }) => ({
        manifest, lifecycle, results, training: training ?? null, leaseCount,
      })),
      learnedModels: snap.learnedModels ?? [],
      finalPanels: snap.finalPanels ?? {},
      finalConflicts: snap.finalConflicts ?? {},
    });
  }

  async function loadAnalytics(digest) {
    requireInitializedSnapshot();
    if (typeof digest !== "string" || !hex64.test(digest)) {
      throw new Error("Analytics digest must be 64 lowercase hex digits.");
    }
    try {
      return plainCopy(await loadAnalyticsImpl(digest));
    } catch (reason) {
      throw new Error(sanitizeMessage(reason?.message ?? "Analytics unavailable."));
    }
  }

  function queryExperimentsList(options = {}) {
    const { snap, status } = requireInitializedSnapshot();
    return plainCopy({ status, ...buildExperimentsListReport(snap, { limit: options?.limit, peers: snap.compute ?? [] }) });
  }

  function queryExperimentShow(options = {}) {
    const { snap, status } = requireInitializedSnapshot();
    const result = buildExperimentShowReport(snap, {
      seriesId: options?.seriesId, limit: options?.limit, beforeRound: options?.beforeRound,
      peers: snap.compute ?? [], runtime: {
        engineVersion: snap.engineVersion, rustWasmSha256: snap.rustWasmSha256,
        schemaSha256: snap.schemaSha256, trainerSha256: snap.trainerSha256,
      },
    });
    return plainCopy({ status, ...result });
  }

  function queryRoundsCompare(options = {}) {
    const { snap, status } = requireInitializedSnapshot();
    return plainCopy({ status, ...buildRoundsCompareReport(snap, options ?? {}) });
  }

  async function queryRoundsCompareInputs(options = {}) {
    const { snap, status } = requireInitializedSnapshot();
    return plainCopy({ status, ...await buildRoundsCompareInputsReport(snap, options ?? {}) });
  }

  async function queryRoundProgress(options = {}) {
    const { status } = requireInitializedSnapshot();
    const validated = validateOperationParams("rounds.progress", options ?? {});
    if (!validated.ok) return plainCopy({ status, ok: false, error: validated.error });
    try {
      const result = await roundProgress(validated.params.seriesId, validated.params.round);
      if (!result?.ok) return plainCopy({ status, ok: false, error: result?.error ?? "Round progress unavailable." });
      return plainCopy({ status, ok: true, report: { progress: result.progress } });
    } catch (reason) {
      return plainCopy({ status, ok: false, error: reason?.message ?? "Round progress unavailable." });
    }
  }

  async function startRoundWatch(options = {}) {
    const { status } = requireInitializedSnapshot();
    const result = await startRoundWatchImpl(options);
    return plainCopy({ status, ...result });
  }

  async function cancelRoundWatch(options = {}) {
    const { status } = requireInitializedSnapshot();
    const result = await cancelRoundWatchImpl(options.id, options.reason);
    return plainCopy({ status, ...result });
  }

  async function queryExperimentPreview(options = {}) {
    const { status } = requireInitializedSnapshot();
    try {
      const preview = await previewLaunch({
        config: options?.config, scheduleLimit: options?.scheduleLimit,
        ...(options?.configFormat ? { configFormat: options.configFormat } : {}),
        observation: options?.observation ?? {
          replicaState: status.replica?.state, connectionState: status.connection?.state,
          applyingSync: Boolean(status.connection?.applyingSync),
        },
      });
      return plainCopy({ status, ok: true, report: { preview } });
    } catch (reason) {
      if (projectPreviewError) return plainCopy({ status, ok: false, error: projectPreviewError(reason) });
      const code = reason?.code ?? "INVALID_LAUNCH_PROPOSAL";
      const message = sanitizeMessage(reason?.message ?? "Launch proposal is invalid.");
      const field = reason?.field ?? null;
      return plainCopy({ status, ok: false, error: {
        code, message, details: reason?.details ?? (field ? { issues: [{ field, code, message }] } : undefined),
      } });
    }
  }
  async function queryExperimentBehavior(options = {}) {
    const { snap, status } = requireInitializedSnapshot();
    const planned = planBehaviorScope(snap, options);
    if (!planned.ok) {
      return plainCopy({ status, ...planned });
    }
    const { rollupOutcomes, fetchMeta } = await fetchBehaviorRollups({
      digests: planned.scope.digestsToFetch,
      loadAnalytics: loadAnalyticsImpl,
      timeoutMs: planned.scope.params.timeoutMs,
      signal,
      now,
    });
    signal.throwIfAborted();
    const result = buildExperimentBehaviorReport(planned.scope, { rollupOutcomes, fetchMeta });
    return plainCopy({ status, ...result });
  }

  async function queryRoundReplay(options = {}) {
    const { snap, status } = requireInitializedSnapshot();
    const result = await executeRoundReplay({
      replica: snap,
      options,
      replayAvailability,
      inspect,
      signal,
      now,
    });
    signal.throwIfAborted();
    return plainCopy({ status, ...result });
  }

  async function queryRoundsAnalyze(options = {}) {
    const { snap, status } = requireInitializedSnapshot();
    const result = await executeRoundsAnalyze({
      replica: snap,
      options,
      replayAvailability,
      inspect,
      signal,
      now,
    });
    signal.throwIfAborted();
    return plainCopy({ status, ...result });
  }

  return Object.freeze({
    replica,
    queryExperimentsList,
    queryExperimentShow,
    queryExperimentBehavior,
    queryRoundsCompare,
    queryRoundsCompareInputs,
    queryRoundProgress,
    startRoundWatch,
    cancelRoundWatch,
    queryRoundReplay,
    queryRoundsAnalyze,
    queryExperimentPreview,
    loadAnalytics,
  });
}
