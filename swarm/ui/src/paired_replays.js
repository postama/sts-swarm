import { replayError } from "./replay_trace.js";

// The session serializes work in its replay worker. Both requests share the
// selection signal, so changing a seed also cancels the queued second replay.
export function loadPairedReplays(session, runs, { signal, reuse, update, progress }) {
  return Promise.all(runs.map(async (run, index) => {
    try {
      const trace = await (reuse?.[index] ?? session.inspect(run.manifest.id, run.result.chunk_index, run.seed, {
        signal, onProgress: (status) => { if (!signal.aborted) progress?.(index, status); },
      }));
      if (!signal.aborted) update(index, { trace });
    } catch (reason) {
      if (!signal.aborted) update(index, { error: replayError(reason.message) });
    }
  }));
}
