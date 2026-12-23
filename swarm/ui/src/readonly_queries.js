import {
  buildExperimentBehaviorReport,
  fetchBehaviorRollups,
  planBehaviorScope,
} from "./behavior_report.js";
import {
  executeRoundReplay,
  executeRoundsAnalyze,
} from "./replay_report.js";

function plainCopy(value) {
  return JSON.parse(JSON.stringify(value));
}

export function createReadOnlyQueries({
  requireInitializedSnapshot,
  loadAnalytics,
  replayAvailability,
  inspect,
  signal,
  now,
}) {
  async function queryExperimentBehavior(options = {}) {
    const { snap, status } = requireInitializedSnapshot();
    const planned = planBehaviorScope(snap, options);
    if (!planned.ok) {
      return plainCopy({ status, ...planned });
    }
    const { rollupOutcomes, fetchMeta } = await fetchBehaviorRollups({
      digests: planned.scope.digestsToFetch,
      loadAnalytics,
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
    queryExperimentBehavior,
    queryRoundReplay,
    queryRoundsAnalyze,
  });
}
