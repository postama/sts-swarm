import { setTimeout as delay } from "node:timers/promises";
import { DAEMON_SCHEMA_VERSION, SpireError } from "./config.mjs";
import { DEFAULT_STALL_WINDOW_MS } from "../ui/src/operation_rules.js";

const DEFAULT_POLL_INTERVAL_MS = 250;
export { DEFAULT_STALL_WINDOW_MS };
const MAX_POLL_TIMEOUT_MS = 10_000;

function isConnectedState(response) {
  const connState = response?.connection?.state;
  return connState === "synced" ||
    connState === "connected_peers" ||
    connState === "direct_peers_only" ||
    connState === "relay_only" ||
    connState === "syncing";
}

function isOfflineCached(response) {
  const connState = response?.connection?.state;
  return response?.state === "cached_offline" ||
    response?.coverage?.state === "cached_offline" ||
    connState === "disconnected" ||
    connState === "connecting";
}

function buildWaitPayload({
  ok,
  waitStatus,
  seriesId,
  round,
  startedAt,
  observedAt,
  timeoutMs,
  deadline,
  stallWindowMs,
  lastProgressAt,
  lastResponse,
  lastProgress,
  cachedOffline = false,
  interveningDisconnect = false,
  reason,
  errorCode = null,
  errorMessage = null,
}) {
  const elapsedMs = Math.max(0, observedAt - startedAt);
  const remainingTimeoutMs = Math.max(0, deadline - observedAt);
  const noProgressMs = lastProgressAt != null ? Math.max(0, observedAt - lastProgressAt) : 0;

  const progress = lastProgress
    ? {
      seriesFound: Boolean(lastProgress.seriesFound),
      seriesPaused: Boolean(lastProgress.seriesPaused),
      manifestIds: lastProgress.manifestIds ?? { train: null, eval: null },
      train: lastProgress.train ?? null,
      evaluation: lastProgress.evaluation ?? null,
      complete: Boolean(lastProgress.complete),
      paused: Boolean(lastProgress.paused),
      canceled: Boolean(lastProgress.canceled),
      lastActivityAt: lastProgress.lastActivityAt ?? null,
      reason: lastProgress.reason ?? reason,
    }
    : null;

  const base = {
    ok,
    schemaVersion: DAEMON_SCHEMA_VERSION,
    observedAt,
    ...(lastResponse ? {
      state: lastResponse.state,
      scope: lastResponse.scope,
      connection: lastResponse.connection,
      sync: lastResponse.sync,
      coverage: lastResponse.coverage,
    } : {}),
    wait: {
      seriesId,
      round,
      status: waitStatus,
      cachedOffline: Boolean(cachedOffline),
      offlineLabel: cachedOffline ? "cached_offline" : null,
      interveningDisconnect: Boolean(interveningDisconnect),
      startedAt,
      observedAt,
      elapsedMs,
      timeoutMs,
      remainingTimeoutMs,
      stallCriterion: {
        windowMs: stallWindowMs,
        measuredFrom: "last_observed_progress_change",
        connectedOnly: true,
        noProgressMs,
        lastProgressAt,
      },
      reason,
      progress,
    },
  };

  if (!ok) {
    base.error = {
      code: errorCode ?? "WAIT_FAILED",
      message: errorMessage ?? reason,
    };
  }
  return base;
}

export async function waitForRound({
  poll,
  seriesId,
  round,
  timeoutMs,
  stallMs = DEFAULT_STALL_WINDOW_MS,
  pollIntervalMs = DEFAULT_POLL_INTERVAL_MS,
  now = () => Date.now(),
  sleep = (ms) => delay(ms),
}) {
  const startedAt = now();
  const deadline = startedAt + timeoutMs;
  const stallWindowMs = stallMs;
  let lastResponse = null;
  let lastProgress = null;
  let lastProgressKey = null;
  let lastProgressAt = null;
  let lastObservedAt = startedAt;
  let interveningDisconnect = false;
  let polls = 0;

  const buildTimeoutResult = (observedAt = now()) => {
    const reason = `Timed out after ${timeoutMs}ms waiting for series '${seriesId}' round ${round}. Last state: ${lastProgress?.reason ?? "pending"}`;
    return buildWaitPayload({
      ok: false,
      waitStatus: "timeout",
      seriesId,
      round,
      startedAt,
      observedAt: Math.max(observedAt, lastObservedAt),
      timeoutMs,
      deadline,
      stallWindowMs,
      lastProgressAt,
      lastResponse,
      lastProgress,
      interveningDisconnect,
      reason,
      errorCode: "WAIT_TIMEOUT",
      errorMessage: reason,
    });
  };

  while (true) {
    const remainingBeforePoll = deadline - now();
    if (polls > 0 && remainingBeforePoll <= 0) {
      return buildTimeoutResult(now());
    }

    const pollBudgetMs = Math.max(1, remainingBeforePoll);
    const pollTimeoutMs = Math.max(1, Math.min(MAX_POLL_TIMEOUT_MS, pollBudgetMs));
    const pollController = new AbortController();
    let deadlineTimer = null;
    let pollTimedOut = false;

    let response;
    try {
      const pollPromise = Promise.resolve().then(() => poll({
        remainingMs: pollBudgetMs,
        timeoutMs: pollTimeoutMs,
        deadline,
        signal: pollController.signal,
      }));
      // Prevent unhandled rejection if the deadline timer wins before pollPromise settles.
      pollPromise.catch(() => {});

      const deadlinePromise = new Promise((resolve) => {
        deadlineTimer = setTimeout(() => {
          pollTimedOut = true;
          pollController.abort();
          resolve({ __waitTimedOut: true });
        }, pollBudgetMs);
        deadlineTimer.unref?.();
      });

      const raced = await Promise.race([pollPromise, deadlinePromise]);
      clearTimeout(deadlineTimer);
      deadlineTimer = null;

      if (pollTimedOut || raced?.__waitTimedOut) {
        return buildTimeoutResult(now());
      }
      response = raced;
    } catch (error) {
      if (deadlineTimer !== null) {
        clearTimeout(deadlineTimer);
        deadlineTimer = null;
      }
      const observedAt = now();
      const code = error instanceof SpireError ? error.code : "DISCONNECTED";
      if (
        pollTimedOut ||
        (code === "REQUEST_TIMEOUT" && (observedAt >= deadline || pollBudgetMs <= MAX_POLL_TIMEOUT_MS))
      ) {
        return buildTimeoutResult(observedAt);
      }
      interveningDisconnect = true;
      const reason = error?.message ?? "Lost connection to swarm daemon while waiting for round.";
      return buildWaitPayload({
        ok: false,
        waitStatus: "disconnected",
        seriesId,
        round,
        startedAt,
        observedAt,
        timeoutMs,
        deadline,
        stallWindowMs,
        lastProgressAt,
        lastResponse,
        lastProgress,
        interveningDisconnect: true,
        reason,
        errorCode: code === "DAEMON_NOT_RUNNING" || code === "IPC_ERROR" || code === "REQUEST_TIMEOUT"
          ? "DISCONNECTED"
          : code,
        errorMessage: reason,
      });
    }

    const observedAt = now();
    if (observedAt >= deadline) {
      return buildTimeoutResult(observedAt);
    }
    lastObservedAt = observedAt;
    polls += 1;

    if (!response?.ok) {
      const code = response?.error?.code ?? "QUERY_FAILED";
      const message = response?.error?.message ?? "Round progress query failed.";
      const isDisconnect = code === "BROWSER_UNAVAILABLE" || code === "SHUTDOWN_IN_PROGRESS" || code === "OBSERVER_NOT_READY";
      if (isDisconnect) interveningDisconnect = true;
      return buildWaitPayload({
        ok: false,
        waitStatus: isDisconnect ? "disconnected" : "error",
        seriesId,
        round,
        startedAt,
        observedAt,
        timeoutMs,
        deadline,
        stallWindowMs,
        lastProgressAt,
        lastResponse: response?.state ? response : lastResponse,
        lastProgress,
        interveningDisconnect,
        reason: message,
        errorCode: isDisconnect ? "DISCONNECTED" : code,
        errorMessage: message,
      });
    }

    lastResponse = response;
    const progress = response.progress ?? null;
    if (progress) {
      lastProgress = progress;
      if (lastProgressKey === null || progress.progressKey !== lastProgressKey) {
        lastProgressKey = progress.progressKey;
        lastProgressAt = observedAt;
      }
    }

    if (progress?.complete) {
      const cachedOffline = isOfflineCached(response);
      return buildWaitPayload({
        ok: true,
        waitStatus: "completed",
        seriesId,
        round,
        startedAt,
        observedAt,
        timeoutMs,
        deadline,
        stallWindowMs,
        lastProgressAt,
        lastResponse,
        lastProgress,
        cachedOffline,
        interveningDisconnect,
        reason: cachedOffline
          ? `${progress.reason} (verified from cached_offline replica)`
          : progress.reason,
      });
    }

    if (progress?.canceled) {
      return buildWaitPayload({
        ok: false,
        waitStatus: "canceled",
        seriesId,
        round,
        startedAt,
        observedAt,
        timeoutMs,
        deadline,
        stallWindowMs,
        lastProgressAt,
        lastResponse,
        lastProgress,
        interveningDisconnect,
        reason: progress.reason,
        errorCode: "ROUND_CANCELED",
        errorMessage: progress.reason,
      });
    }

    if (progress?.paused) {
      return buildWaitPayload({
        ok: false,
        waitStatus: "paused",
        seriesId,
        round,
        startedAt,
        observedAt,
        timeoutMs,
        deadline,
        stallWindowMs,
        lastProgressAt,
        lastResponse,
        lastProgress,
        interveningDisconnect,
        reason: progress.reason,
        errorCode: "ROUND_PAUSED",
        errorMessage: progress.reason,
      });
    }

    const connState = response.connection?.state;
    if (connState === "disconnected" || connState === "closed" || connState === "admission_rejected" || connState === "engine_mismatch" || connState === "control_failed") {
      interveningDisconnect = true;
      const reason = `Swarm connection is ${connState}; cannot observe further progress for round ${round}.`;
      return buildWaitPayload({
        ok: false,
        waitStatus: "disconnected",
        seriesId,
        round,
        startedAt,
        observedAt,
        timeoutMs,
        deadline,
        stallWindowMs,
        lastProgressAt,
        lastResponse,
        lastProgress,
        interveningDisconnect: true,
        reason,
        errorCode: "DISCONNECTED",
        errorMessage: reason,
      });
    }

    const connected = isConnectedState(response);
    const noProgressMs = lastProgressAt != null ? Math.max(0, observedAt - lastProgressAt) : 0;
    if (connected && polls > 1 && stallWindowMs > 0 && noProgressMs >= stallWindowMs && stallWindowMs < timeoutMs) {
      const reason = `No round ${round} progress observed for ${noProgressMs}ms (stall threshold ${stallWindowMs}ms). Last state: ${progress?.reason ?? "pending"}`;
      return buildWaitPayload({
        ok: false,
        waitStatus: "stalled",
        seriesId,
        round,
        startedAt,
        observedAt,
        timeoutMs,
        deadline,
        stallWindowMs,
        lastProgressAt,
        lastResponse,
        lastProgress,
        interveningDisconnect,
        reason,
        errorCode: "ROUND_STALLED",
        errorMessage: reason,
      });
    }

    const remaining = deadline - observedAt;
    if (remaining <= 0) {
      const reason = `Timed out after ${timeoutMs}ms waiting for series '${seriesId}' round ${round}. Last state: ${progress?.reason ?? "pending"}`;
      return buildWaitPayload({
        ok: false,
        waitStatus: "timeout",
        seriesId,
        round,
        startedAt,
        observedAt: lastObservedAt,
        timeoutMs,
        deadline,
        stallWindowMs,
        lastProgressAt,
        lastResponse,
        lastProgress,
        interveningDisconnect,
        reason,
        errorCode: "WAIT_TIMEOUT",
        errorMessage: reason,
      });
    }

    await sleep(Math.min(pollIntervalMs, remaining));
  }
}
