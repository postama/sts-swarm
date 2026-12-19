import { pairObservations } from "./behavior_patterns.js";
import { replayUnavailable } from "./replay_trace.js";

export function inReplayWindow(session, pair) {
  return [pair.baseline, pair.comparison].every(({ result }) => session.replayAvailability(result.digest));
}

export async function analyzeReplayPairs(session, pairs, { signal, record, progress }) {
  for (const pair of pairs) {
    if (signal.aborted) return;
    if (!inReplayWindow(session, pair)) {
      record(pair, "outside");
      continue;
    }
    let status = "analyzed", observations;
    try {
      const traces = [];
      for (const { manifest, result, seed } of [pair.baseline, pair.comparison]) {
        signal.throwIfAborted();
        traces.push(await session.inspect(manifest.id, result.chunk_index, seed, { signal, kind: "analysis", onProgress: progress }));
      }
      signal.throwIfAborted();
      observations = pairObservations(pair, traces);
    } catch (error) {
      if (signal.aborted) return;
      status = !inReplayWindow(session, pair) ? "outside"
        : replayUnavailable(error.message) ? "unavailable" : "failed";
    }
    record(pair, status, observations);
    // Yield between pairs so opening a replay can interrupt the next request.
    await new Promise((resolve) => setTimeout(resolve, 0));
  }
}
