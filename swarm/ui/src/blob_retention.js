import { learnedWorkload } from "../../web/protocol.mjs";

export const modelRetentionRounds = 3;
export const tacticalReplayRounds = (manifest) => manifest.tactical_replay_rounds ?? 3;

export function needsModelBytes({ state, end }) {
  return state.lifecycle.status !== "canceled" &&
    (end == null || (state.manifest.phase === "train" && !state.training));
}

export function obsoleteBlobs(runs, trainedRounds) {
  const keep = new Set();
  const obsolete = new Set();
  for (const { state, end } of runs) {
    const { manifest, training, results } = state;
    if (!learnedWorkload(manifest.workload)) continue;
    const latest = trainedRounds.get(manifest.series_id) ?? 0;
    const keepExperience = manifest.round > latest - tacticalReplayRounds(manifest);
    for (const { digest } of results.values()) (keepExperience ? keep : obsolete).add(digest);

    const keepRecentModel = manifest.round > latest - modelRetentionRounds;
    (keepRecentModel || end == null ? keep : obsolete).add(manifest.model_revision);
    if (training) {
      (keepRecentModel ? keep : obsolete).add(training.model_revision);
      if (training.analytics_revision) keep.add(training.analytics_revision);
    }
  }
  return [...obsolete].filter((digest) => !keep.has(digest));
}
