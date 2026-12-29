import { chmod, mkdir, unlink } from "node:fs/promises";
import { createConnection, createServer } from "node:net";
import { dirname } from "node:path";
import {
  DAEMON_SCHEMA_VERSION,
  DEFAULT_IPC_TIMEOUT_MS,
  MAX_IPC_REQUEST_BYTES,
  MAX_IPC_RESPONSE_BYTES,
  SpireError,
} from "./config.mjs";
import { validateRequestId } from "./controller_store.mjs";
import { assertLaunchConfigObject } from "./launch_config.mjs";
import { buildErrorResponse } from "./status.mjs";
import { MAX_EXTEND_ROUNDS, MAX_SERIES_ID_LENGTH, validateOperationParams } from "../ui/src/operation_rules.js";

import {
  MAX_EVENT_LIST_LIMIT,
  MAX_WATCH_LIST_LIMIT,
  MAX_WATCH_TIMEOUT_MS,
  MIN_WATCH_TIMEOUT_MS,
  VALID_DECISION_ACTIONS,
  VALID_EVENT_KINDS,
  VALID_EVENT_STATUSES,
  VALID_WATCH_MODES,
  VALID_WATCH_STATUSES,
  validateEventId,
  validateFollowUpBudget,
  validateWatchId,
} from "./watch_ledger.mjs";

const ALLOWED_IPC_ACTIONS = new Set([
  "ping",
  "status",
  "reconnect",
  "stop",
  "experiments.list",
  "experiments.show",
  "experiments.behavior",
  "experiments.preview",
  "experiments.launch",
  "experiments.extend",
  "experiments.pause",
  "experiments.resume",
  "rounds.compare",
  "rounds.compare_inputs",
  "rounds.progress",
  "rounds.wait",
  "rounds.replay",
  "rounds.analyze",
  "watches.create",
  "watches.list",
  "watches.show",
  "watches.cancel",
  "events.list",
  "events.decide",
]);

function assertAllowedKeys(obj, allowed, context) {
  const unknown = Object.keys(obj).filter((key) => !allowed.includes(key));
  if (unknown.length) {
    throw new SpireError("BAD_REQUEST", `${context} contains unsupported fields: ${unknown.sort().join(", ")}.`);
  }
}

function validateSeriesId(value) {
  if (typeof value !== "string" || !value.trim() || value.length > MAX_SERIES_ID_LENGTH) {
    throw new SpireError("BAD_REQUEST", `seriesId must be a non-empty string (at most ${MAX_SERIES_ID_LENGTH} characters).`);
  }
  return value.trim();
}

function validateSharedOperation(action, params) {
  const result = validateOperationParams(action, params, { errorCode: "BAD_REQUEST" });
  if (!result.ok) throw new SpireError(result.error.code, result.error.message, result.error.details);
  return result.params;
}

function validateIntRange(value, name, min, max) {
  if (!Number.isInteger(value) || value < min || (max !== undefined && value > max)) {
    const range = max !== undefined ? `between ${min} and ${max}` : `>= ${min}`;
    throw new SpireError("BAD_REQUEST", `${name} must be an integer ${range}.`);
  }
  return value;
}

export function validateIpcParams(action, rawParams) {
  if (["ping", "status", "reconnect", "stop"].includes(action)) {
    if (rawParams !== undefined) {
      throw new SpireError("BAD_REQUEST", `Action '${action}' does not accept parameters.`);
    }
    return undefined;
  }

  if (action === "experiments.list") {
    if (rawParams === undefined) return {};
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) throw new SpireError("BAD_REQUEST", "experiments.list params must be a JSON object.");
    assertAllowedKeys(rawParams, ["limit"], "experiments.list params");
    return validateSharedOperation(action, rawParams);
  }

  if (action === "experiments.show") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) throw new SpireError("BAD_REQUEST", "experiments.show requires a params object.");
    assertAllowedKeys(rawParams, ["seriesId", "limit", "beforeRound"], "experiments.show params");
    return validateSharedOperation(action, rawParams);
  }

  if (action === "experiments.behavior") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) throw new SpireError("BAD_REQUEST", "experiments.behavior requires a params object.");
    assertAllowedKeys(rawParams, ["seriesId", "fromRound", "toRound", "character", "minOffers", "tableLimit", "timeoutMs"], "experiments.behavior params");
    return validateSharedOperation(action, rawParams);
  }

  if (action === "experiments.preview") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) throw new SpireError("BAD_REQUEST", "experiments.preview requires a params object.");
    assertAllowedKeys(rawParams, ["config", "scheduleLimit"], "experiments.preview params");
    return { config: assertLaunchConfigObject(rawParams.config), ...validateSharedOperation(action, rawParams) };
  }

  if (action === "experiments.launch") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "experiments.launch requires a params object.");
    }
    assertAllowedKeys(rawParams, ["config", "requestId"], "experiments.launch params");
    const requestId = validateRequestId(rawParams.requestId);
    const config = assertLaunchConfigObject(rawParams.config);
    return { config, requestId };
  }

  if (action === "experiments.extend") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "experiments.extend requires a params object.");
    }
    assertAllowedKeys(rawParams, ["seriesId", "rounds", "requestId"], "experiments.extend params");
    const seriesId = validateSeriesId(rawParams.seriesId);
    const rounds = validateIntRange(rawParams.rounds, "rounds", 1, MAX_EXTEND_ROUNDS);
    const requestId = validateRequestId(rawParams.requestId);
    return { seriesId, rounds, requestId };
  }

  if (action === "experiments.pause" || action === "experiments.resume") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", `${action} requires a params object.`);
    }
    assertAllowedKeys(rawParams, ["seriesId", "requestId"], `${action} params`);
    const seriesId = validateSeriesId(rawParams.seriesId);
    const requestId = validateRequestId(rawParams.requestId);
    return { seriesId, requestId };
  }

  if (action === "rounds.compare") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) throw new SpireError("BAD_REQUEST", "rounds.compare requires a params object.");
    assertAllowedKeys(rawParams, ["seriesId", "baselineRound", "comparisonRound", "seed"], "rounds.compare params");
    return validateSharedOperation(action, rawParams);
  }

  if (action === "rounds.compare_inputs") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) throw new SpireError("BAD_REQUEST", "rounds.compare_inputs requires a params object.");
    assertAllowedKeys(rawParams, ["seriesId", "baselineRound", "comparisonRound", "offset", "limit"], "rounds.compare_inputs params");
    return validateSharedOperation(action, rawParams);
  }

  if (action === "rounds.progress") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) throw new SpireError("BAD_REQUEST", "rounds.progress requires a params object.");
    assertAllowedKeys(rawParams, ["seriesId", "round"], "rounds.progress params");
    return validateSharedOperation(action, rawParams);
  }

  if (action === "rounds.wait") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) throw new SpireError("BAD_REQUEST", "rounds.wait requires a params object.");
    assertAllowedKeys(rawParams, ["seriesId", "round", "timeoutMs", "stallMs"], "rounds.wait params");
    return validateSharedOperation(action, rawParams);
  }

  if (action === "rounds.replay") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) throw new SpireError("BAD_REQUEST", "rounds.replay requires a params object.");
    assertAllowedKeys(rawParams, ["seriesId", "round", "seed", "phase", "cursor", "windowSize", "timeoutMs"], "rounds.replay params");
    return validateSharedOperation(action, rawParams);
  }

  if (action === "rounds.analyze") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) throw new SpireError("BAD_REQUEST", "rounds.analyze requires a params object.");
    assertAllowedKeys(rawParams, ["seriesId", "baselineRound", "comparisonRound", "limit", "character", "seeds", "exampleLimit", "exampleOffset", "findingId", "findingLimit", "findingOffset", "opportunityLimit", "opportunityOffset", "timeoutMs"], "rounds.analyze params");
    return validateSharedOperation(action, rawParams);
  }

  if (action === "watches.create") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "watches.create requires a params object.");
    }
    assertAllowedKeys(
      rawParams,
      [
        "watchId",
        "seriesId",
        "round",
        "timeoutMs",
        "stallMs",
        "mode",
        "unattendedOptIn",
        "followUpBudget",
        "label",
      ],
      "watches.create params",
    );
    const params = {
      seriesId: validateSeriesId(rawParams.seriesId),
      round: validateIntRange(rawParams.round, "round", 1, Number.MAX_SAFE_INTEGER),
    };
    if (rawParams.watchId !== undefined && rawParams.watchId !== null) {
      params.watchId = validateWatchId(rawParams.watchId);
    }
    if (rawParams.timeoutMs !== undefined && rawParams.timeoutMs !== null) {
      params.timeoutMs = validateIntRange(
        rawParams.timeoutMs,
        "timeoutMs",
        MIN_WATCH_TIMEOUT_MS,
        MAX_WATCH_TIMEOUT_MS,
      );
    }
    if (rawParams.stallMs !== undefined && rawParams.stallMs !== null) {
      params.stallMs = validateIntRange(rawParams.stallMs, "stallMs", 0, MAX_WATCH_TIMEOUT_MS);
    }
    if (rawParams.mode !== undefined && rawParams.mode !== null) {
      if (typeof rawParams.mode !== "string" || !VALID_WATCH_MODES.includes(rawParams.mode.trim())) {
        throw new SpireError("BAD_REQUEST", `mode must be one of: ${VALID_WATCH_MODES.join(", ")}.`);
      }
      params.mode = rawParams.mode.trim();
    }
    if (rawParams.unattendedOptIn !== undefined && rawParams.unattendedOptIn !== null) {
      if (typeof rawParams.unattendedOptIn !== "boolean") {
        throw new SpireError("BAD_REQUEST", "unattendedOptIn must be a boolean.");
      }
      params.unattendedOptIn = rawParams.unattendedOptIn;
    }
    if (rawParams.followUpBudget !== undefined && rawParams.followUpBudget !== null) {
      params.followUpBudget = validateFollowUpBudget(rawParams.followUpBudget);
    }
    if (rawParams.label !== undefined && rawParams.label !== null) {
      if (typeof rawParams.label !== "string" || rawParams.label.trim().length > 256) {
        throw new SpireError("BAD_REQUEST", "label must be a string of at most 256 characters.");
      }
      params.label = rawParams.label.trim();
    }
    if (params.mode === "unattended") {
      if (params.unattendedOptIn !== true) {
        throw new SpireError(
          "UNATTENDED_OPT_IN_REQUIRED",
          "Unattended watch mode requires explicit unattendedOptIn: true.",
        );
      }
      if (!params.followUpBudget) {
        throw new SpireError(
          "BAD_REQUEST",
          "Unattended watch mode requires an explicit bounded followUpBudget.",
        );
      }
    }
    return params;
  }

  if (action === "watches.list") {
    if (rawParams === undefined) return {};
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "watches.list params must be a JSON object.");
    }
    assertAllowedKeys(rawParams, ["status", "seriesId", "limit"], "watches.list params");
    const params = {};
    if (rawParams.status !== undefined && rawParams.status !== null) {
      if (typeof rawParams.status !== "string" || !VALID_WATCH_STATUSES.includes(rawParams.status.trim())) {
        throw new SpireError("BAD_REQUEST", `status must be one of: ${VALID_WATCH_STATUSES.join(", ")}.`);
      }
      params.status = rawParams.status.trim();
    }
    if (rawParams.seriesId !== undefined && rawParams.seriesId !== null) {
      params.seriesId = validateSeriesId(rawParams.seriesId);
    }
    if (rawParams.limit !== undefined && rawParams.limit !== null) {
      params.limit = validateIntRange(rawParams.limit, "limit", 1, MAX_WATCH_LIST_LIMIT);
    }
    return params;
  }

  if (action === "watches.show" || action === "watches.cancel") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", `${action} requires a params object.`);
    }
    const allowed = action === "watches.cancel" ? ["watchId", "reason"] : ["watchId"];
    assertAllowedKeys(rawParams, allowed, `${action} params`);
    const params = { watchId: validateWatchId(rawParams.watchId) };
    if (action === "watches.cancel" && rawParams.reason !== undefined && rawParams.reason !== null) {
      if (typeof rawParams.reason !== "string" || rawParams.reason.trim().length > 512) {
        throw new SpireError("BAD_REQUEST", "reason must be a string of at most 512 characters.");
      }
      params.reason = rawParams.reason.trim();
    }
    return params;
  }

  if (action === "events.list") {
    if (rawParams === undefined) return {};
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "events.list params must be a JSON object.");
    }
    assertAllowedKeys(
      rawParams,
      ["watchId", "status", "kind", "actionableOnly", "pendingOnly", "limit"],
      "events.list params",
    );
    const params = {};
    if (rawParams.watchId !== undefined && rawParams.watchId !== null) {
      params.watchId = validateWatchId(rawParams.watchId);
    }
    if (rawParams.status !== undefined && rawParams.status !== null) {
      if (typeof rawParams.status !== "string" || !VALID_EVENT_STATUSES.includes(rawParams.status.trim())) {
        throw new SpireError("BAD_REQUEST", `status must be one of: ${VALID_EVENT_STATUSES.join(", ")}.`);
      }
      params.status = rawParams.status.trim();
    }
    if (rawParams.kind !== undefined && rawParams.kind !== null) {
      if (typeof rawParams.kind !== "string" || !VALID_EVENT_KINDS.includes(rawParams.kind.trim())) {
        throw new SpireError("BAD_REQUEST", `kind must be one of: ${VALID_EVENT_KINDS.join(", ")}.`);
      }
      params.kind = rawParams.kind.trim();
    }
    if (rawParams.actionableOnly !== undefined && rawParams.actionableOnly !== null) {
      if (typeof rawParams.actionableOnly !== "boolean") {
        throw new SpireError("BAD_REQUEST", "actionableOnly must be a boolean.");
      }
      params.actionableOnly = rawParams.actionableOnly;
    }
    if (rawParams.pendingOnly !== undefined && rawParams.pendingOnly !== null) {
      if (typeof rawParams.pendingOnly !== "boolean") {
        throw new SpireError("BAD_REQUEST", "pendingOnly must be a boolean.");
      }
      params.pendingOnly = rawParams.pendingOnly;
    }
    if (rawParams.limit !== undefined && rawParams.limit !== null) {
      params.limit = validateIntRange(rawParams.limit, "limit", 1, MAX_EVENT_LIST_LIMIT);
    }
    return params;
  }

  if (action === "events.decide") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "events.decide requires a params object.");
    }
    assertAllowedKeys(
      rawParams,
      ["eventId", "watchId", "action", "summary", "recommendation", "launchConfig", "consumerId"],
      "events.decide params",
    );
    const eventId = validateEventId(rawParams.eventId);
    if (typeof rawParams.action !== "string" || !VALID_DECISION_ACTIONS.includes(rawParams.action.trim())) {
      throw new SpireError("BAD_REQUEST", `action must be one of: ${VALID_DECISION_ACTIONS.join(", ")}.`);
    }
    const actionName = rawParams.action.trim();
    const params = { eventId, action: actionName };
    if (rawParams.watchId !== undefined && rawParams.watchId !== null) {
      params.watchId = validateWatchId(rawParams.watchId);
    }
    if (rawParams.summary !== undefined && rawParams.summary !== null) {
      if (typeof rawParams.summary !== "string" || rawParams.summary.trim().length > 2048) {
        throw new SpireError("BAD_REQUEST", "summary must be a string of at most 2048 characters.");
      }
      params.summary = rawParams.summary.trim();
    }
    if (rawParams.recommendation !== undefined && rawParams.recommendation !== null) {
      if (typeof rawParams.recommendation !== "object" || Array.isArray(rawParams.recommendation)) {
        throw new SpireError("BAD_REQUEST", "recommendation must be a JSON object.");
      }
      params.recommendation = rawParams.recommendation;
    }
    if (rawParams.consumerId !== undefined && rawParams.consumerId !== null) {
      if (typeof rawParams.consumerId !== "string" || !rawParams.consumerId.trim() || rawParams.consumerId.trim().length > 128) {
        throw new SpireError("BAD_REQUEST", "consumerId must be a non-empty string (at most 128 characters).");
      }
      params.consumerId = rawParams.consumerId.trim();
    }
    if (rawParams.launchConfig !== undefined && rawParams.launchConfig !== null) {
      params.launchConfig = assertLaunchConfigObject(rawParams.launchConfig);
    }
    if (actionName === "launch" && !params.launchConfig) {
      throw new SpireError("BAD_REQUEST", "events.decide with action 'launch' requires launchConfig.");
    }
    return params;
  }

  throw new SpireError("BAD_REQUEST", "Unsupported daemon action.");
}

function validateIpcRequest(line) {
  let parsed;
  try {
    parsed = JSON.parse(line);
  } catch {
    throw new SpireError("BAD_REQUEST", "IPC request must be valid JSON.");
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    throw new SpireError("BAD_REQUEST", "IPC request must be a JSON object.");
  }
  const keys = Object.keys(parsed);
  if (keys.some((key) => key !== "action" && key !== "version" && key !== "params")) {
    throw new SpireError("BAD_REQUEST", "IPC request contains unsupported fields.");
  }
  if (parsed.version !== undefined && parsed.version !== DAEMON_SCHEMA_VERSION) {
    throw new SpireError("BAD_REQUEST", `Unsupported IPC protocol version: ${parsed.version}.`);
  }
  if (typeof parsed.action !== "string" || !ALLOWED_IPC_ACTIONS.has(parsed.action)) {
    throw new SpireError("BAD_REQUEST", "Unsupported daemon action.");
  }
  const params = validateIpcParams(parsed.action, parsed.params);
  return {
    action: parsed.action,
    version: DAEMON_SCHEMA_VERSION,
    ...(params !== undefined ? { params } : {}),
  };
}

function serializeBoundedResponse(payload) {
  let text = `${JSON.stringify(payload)}\n`;
  if (Buffer.byteLength(text) > MAX_IPC_RESPONSE_BYTES) {
    text = `${JSON.stringify(buildErrorResponse("RESPONSE_TOO_LARGE", "Daemon response exceeded maximum allowed size."))}\n`;
  }
  return text;
}

export async function createIpcServer(socketPath, onAction, { readTimeoutMs = 5_000 } = {}) {
  await mkdir(dirname(socketPath), { recursive: true, mode: 0o700 });
  const activeSockets = new Set();

  const server = createServer((socket) => {
    activeSockets.add(socket);
    let buffer = Buffer.alloc(0);
    let handled = false;

    const finish = (response) => {
      if (handled) return;
      handled = true;
      clearTimeout(timer);
      if (!socket.destroyed && socket.writable) {
        socket.end(serializeBoundedResponse(response));
      }
    };

    const timer = setTimeout(() => {
      finish(buildErrorResponse("REQUEST_TIMEOUT", "IPC request timed out."));
    }, readTimeoutMs);

    socket.on("error", () => {
      // Client disconnects must never crash or stop the daemon.
      clearTimeout(timer);
    });

    socket.on("close", () => {
      clearTimeout(timer);
      activeSockets.delete(socket);
    });

    socket.on("data", (chunk) => {
      if (handled) return;
      if (buffer.length + chunk.length > MAX_IPC_REQUEST_BYTES) {
        finish(buildErrorResponse("PAYLOAD_TOO_LARGE", `IPC request exceeds ${MAX_IPC_REQUEST_BYTES} bytes.`));
        return;
      }
      buffer = buffer.length ? Buffer.concat([buffer, chunk]) : Buffer.from(chunk);
      const newline = buffer.indexOf(0x0a);
      if (newline === -1) return;

      const line = buffer.subarray(0, newline).toString("utf8").trim();
      handled = true;
      clearTimeout(timer);

      let request;
      try {
        request = validateIpcRequest(line);
      } catch (error) {
        if (!socket.destroyed && socket.writable) {
          socket.end(serializeBoundedResponse(buildErrorResponse(error.code ?? "BAD_REQUEST", error.message, {}, error.details)));
        }
        return;
      }

      const requestController = new AbortController();
      socket.once("close", () => requestController.abort());
      Promise.resolve()
        .then(() => onAction(request.action === "rounds.wait" ? { ...request, signal: requestController.signal } : request))
        .then((result) => {
          if (!socket.destroyed && socket.writable) {
            socket.end(serializeBoundedResponse(result));
          }
        })
        .catch((error) => {
          const code = error instanceof SpireError ? error.code : "INTERNAL_ERROR";
          const message = error?.message ?? "Daemon request failed.";
          if (!socket.destroyed && socket.writable) {
            socket.end(serializeBoundedResponse(buildErrorResponse(code, message)));
          }
        });
    });
  });

  await new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(socketPath, () => {
      server.removeListener("error", reject);
      resolve();
    });
  });

  await chmod(socketPath, 0o600).catch(() => {});

  return {
    server,
    close: async () => {
      for (const socket of activeSockets) {
        try { socket.destroy(); } catch {}
      }
      activeSockets.clear();
      await new Promise((resolve) => server.close(() => resolve()));
      await unlink(socketPath).catch(() => {});
    },
  };
}

export function sendIpcRequest(socketPath, action, { params, timeoutMs = DEFAULT_IPC_TIMEOUT_MS, signal } = {}) {
  return new Promise((resolve, reject) => {
    if (signal?.aborted) {
      reject(new SpireError("REQUEST_TIMEOUT", `Timed out waiting for daemon response (${action}).`));
      return;
    }
    const socket = createConnection({ path: socketPath });
    let buffer = Buffer.alloc(0);
    let settled = false;

    const onAbort = () => {
      done(reject, new SpireError("REQUEST_TIMEOUT", `Timed out waiting for daemon response (${action}).`));
    };

    const done = (fn, value) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      signal?.removeEventListener("abort", onAbort);
      socket.destroy();
      fn(value);
    };

    signal?.addEventListener("abort", onAbort, { once: true });

    const timer = setTimeout(() => {
      done(reject, new SpireError("REQUEST_TIMEOUT", `Timed out waiting for daemon response (${action}).`));
    }, timeoutMs);

    socket.once("error", (error) => {
      if (error.code === "ENOENT" || error.code === "ECONNREFUSED") {
        done(reject, new SpireError("DAEMON_NOT_RUNNING", "Observer daemon is not running."));
        return;
      }
      done(reject, new SpireError("IPC_ERROR", `Daemon socket error (${error.code ?? error.message}).`));
    });

    socket.once("connect", () => {
      const request = params !== undefined
        ? { version: DAEMON_SCHEMA_VERSION, action, params }
        : { version: DAEMON_SCHEMA_VERSION, action };
      socket.write(`${JSON.stringify(request)}\n`);
    });

    socket.on("data", (chunk) => {
      if (buffer.length + chunk.length > MAX_IPC_RESPONSE_BYTES) {
        done(reject, new SpireError("RESPONSE_TOO_LARGE", "Daemon response exceeded size limit."));
        return;
      }
      buffer = buffer.length ? Buffer.concat([buffer, chunk]) : Buffer.from(chunk);
      const newline = buffer.indexOf(0x0a);
      if (newline === -1) return;
      const line = buffer.subarray(0, newline).toString("utf8");
      try {
        done(resolve, JSON.parse(line));
      } catch {
        done(reject, new SpireError("IPC_ERROR", "Daemon returned invalid JSON."));
      }
    });

    socket.once("end", () => {
      if (settled) return;
      const line = buffer.toString("utf8").trim();
      if (!line) {
        done(reject, new SpireError("IPC_ERROR", "Daemon closed connection without a response."));
        return;
      }
      try {
        done(resolve, JSON.parse(line));
      } catch {
        done(reject, new SpireError("IPC_ERROR", "Daemon returned invalid JSON."));
      }
    });
  });
}

export async function probeDaemonSocket(socketPath, { timeoutMs = 1_000 } = {}) {
  try {
    const reply = await sendIpcRequest(socketPath, "ping", { timeoutMs });
    return Boolean(reply?.ok && Number.isInteger(reply.pid));
  } catch {
    return false;
  }
}

export async function sendRoundWaitRequest(socketPath, params, { timeoutMs = params.timeoutMs + 5_000, signal, request = (action, opts) => sendIpcRequest(socketPath, action, opts) } = {}) {
  try { return await request("rounds.wait", { params, timeoutMs, signal }); }
  catch (error) {
    const observedAt = Date.now();
    const code = error?.code === "REQUEST_TIMEOUT" ? "WAIT_TIMEOUT" : "DISCONNECTED";
    const message = error?.message ?? "Lost connection to swarm daemon while waiting for round.";
    return { ok: false, schemaVersion: DAEMON_SCHEMA_VERSION, observedAt, state: "browser_unavailable", scope: null, connection: { state: "disconnected" }, sync: null, coverage: null, wait: { seriesId: params.seriesId, round: params.round, status: code === "WAIT_TIMEOUT" ? "timeout" : "disconnected", cachedOffline: false, offlineLabel: null, interveningDisconnect: code === "DISCONNECTED", startedAt: observedAt, observedAt, elapsedMs: 0, timeoutMs: params.timeoutMs, remainingTimeoutMs: 0, stallCriterion: { windowMs: params.stallMs ?? 0, measuredFrom: "last_observed_progress_change", connectedOnly: true, noProgressMs: 0, lastProgressAt: null }, reason: message, progress: null }, error: { code, message } };
  }
}
