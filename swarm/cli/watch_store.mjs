import { createHash, randomBytes, randomUUID } from "node:crypto";
import { chmod, mkdir, open, readFile, rename, unlink } from "node:fs/promises";
import { dirname } from "node:path";
import { SpireError } from "./config.mjs";

export const WATCH_STORE_VERSION = 1;
export const DEFAULT_WATCH_POLL_INTERVAL_MS = 1_000;
export const MIN_WATCH_POLL_INTERVAL_MS = 250;
export const MAX_WATCH_POLL_INTERVAL_MS = 60_000;
export const DEFAULT_WATCH_TIMEOUT_MS = 300_000;
export const MIN_WATCH_TIMEOUT_MS = 1_000;
export const MAX_WATCH_TIMEOUT_MS = 86_400_000;
export const DEFAULT_WATCH_STALL_MS = 30_000;
export const MAX_WATCH_POLL_TIMEOUT_MS = 10_000;
export const MAX_WATCH_LIST_LIMIT = 100;
export const MAX_EVENT_LIST_LIMIT = 100;
export const MAX_ACTIVE_WATCHES = 32;

const ID_RE = /^[A-Za-z0-9_.:-]{1,128}$/;

export const VALID_WATCH_MODES = Object.freeze(["interactive", "unattended"]);
export const VALID_WATCH_STATUSES = Object.freeze([
  "active",
  "completed",
  "stalled",
  "paused",
  "canceled",
  "timed_out",
  "watch_canceled",
]);
export const VALID_EVENT_KINDS = Object.freeze([
  "round_completed",
  "round_stalled",
  "round_paused",
  "round_canceled",
  "watch_timeout",
  "budget_rejected",
]);
export const VALID_EVENT_STATUSES = Object.freeze([
  "pending",
  "decided",
  "executed",
  "uncertain",
]);
export const VALID_DECISION_ACTIONS = Object.freeze([
  "recommend",
  "acknowledge",
  "dismiss",
  "launch",
]);

export function validateWatchId(raw) {
  if (typeof raw !== "string" || !ID_RE.test(raw.trim())) {
    throw new SpireError(
      "BAD_REQUEST",
      "watchId must be 1-128 characters using letters, digits, hyphens, underscores, dots, or colons.",
    );
  }
  return raw.trim();
}

export function validateEventId(raw) {
  if (typeof raw !== "string" || !ID_RE.test(raw.trim())) {
    throw new SpireError(
      "BAD_REQUEST",
      "eventId must be 1-128 characters using letters, digits, hyphens, underscores, dots, or colons.",
    );
  }
  return raw.trim();
}

export function generateWatchId(now = Date.now()) {
  return `watch-${now}-${randomBytes(4).toString("hex")}`;
}

export function deriveFollowUpRequestId(watchId, eventId) {
  const digest = createHash("sha256").update(`${watchId}:${eventId}`).digest("hex").slice(0, 24);
  return `followup-${digest}`;
}

function canonicalStringify(value) {
  if (value === null || typeof value !== "object") return JSON.stringify(value);
  if (Array.isArray(value)) return `[${value.map((item) => canonicalStringify(item)).join(",")}]`;
  const keys = Object.keys(value).sort();
  return `{${keys.map((k) => `${JSON.stringify(k)}:${canonicalStringify(value[k])}`).join(",")}}`;
}

export function computeDecisionHash({ eventId, watchId, action, summary, recommendation, launchConfig }) {
  return createHash("sha256")
    .update(canonicalStringify({
      eventId,
      watchId: watchId ?? null,
      action,
      summary: summary ?? null,
      recommendation: recommendation ?? null,
      launchConfig: launchConfig ?? null,
    }))
    .digest("hex");
}

function sameScope(left, right) {
  return Boolean(
    left && right &&
    left.origin === right.origin &&
    left.room === right.room &&
    left.admin === right.admin &&
    left.engineVersion === right.engineVersion,
  );
}

export function isConnectedWatchState(response) {
  const connState = response?.connection?.state;
  return connState === "synced" ||
    connState === "connected_peers" ||
    connState === "direct_peers_only" ||
    connState === "relay_only" ||
    connState === "syncing";
}

export function validateFollowUpBudget(rawBudget, controllerLimits = null) {
  if (!rawBudget || typeof rawBudget !== "object" || Array.isArray(rawBudget)) {
    throw new SpireError(
      "BAD_REQUEST",
      "followUpBudget must be an object with positive integer maxRounds, maxRunsPerRound, maxTotalRuns, and maxSimulations.",
    );
  }
  const requiredKeys = ["maxRounds", "maxRunsPerRound", "maxTotalRuns", "maxSimulations"];
  const unknown = Object.keys(rawBudget).filter((k) => !requiredKeys.includes(k));
  if (unknown.length > 0) {
    throw new SpireError("BAD_REQUEST", `followUpBudget contains unsupported fields: ${unknown.sort().join(", ")}.`);
  }
  const normalized = {};
  for (const key of requiredKeys) {
    const val = rawBudget[key];
    if (!Number.isSafeInteger(val) || val < 1) {
      throw new SpireError("BAD_REQUEST", `followUpBudget.${key} must be a positive safe integer.`);
    }
    if (controllerLimits && Number.isSafeInteger(controllerLimits[key]) && val > controllerLimits[key]) {
      throw new SpireError(
        "BUDGET_EXCEEDED",
        `followUpBudget.${key} (${val}) exceeds controller limit (${controllerLimits[key]}).`,
        { field: key, requested: val, limit: controllerLimits[key] },
      );
    }
    normalized[key] = val;
  }
  return normalized;
}

export function checkFollowUpLaunchBudget(launchConfig, followUpBudget) {
  if (!followUpBudget) {
    return { allowed: false, code: "FOLLOWUP_BUDGET_REQUIRED", message: "Watch has no follow-up workload budget." };
  }
  const runsPerRound = launchConfig.runsPerRound + launchConfig.evalRuns;
  const totalRuns = launchConfig.rounds * runsPerRound;
  if (launchConfig.rounds > followUpBudget.maxRounds) {
    return {
      allowed: false,
      code: "FOLLOWUP_BUDGET_EXCEEDED",
      message: `Follow-up launch rounds (${launchConfig.rounds}) exceeds watch followUpBudget.maxRounds (${followUpBudget.maxRounds}).`,
      details: { field: "maxRounds", requested: launchConfig.rounds, limit: followUpBudget.maxRounds },
    };
  }
  if (runsPerRound > followUpBudget.maxRunsPerRound) {
    return {
      allowed: false,
      code: "FOLLOWUP_BUDGET_EXCEEDED",
      message: `Follow-up launch runs per round (${runsPerRound}) exceeds watch followUpBudget.maxRunsPerRound (${followUpBudget.maxRunsPerRound}).`,
      details: { field: "maxRunsPerRound", requested: runsPerRound, limit: followUpBudget.maxRunsPerRound },
    };
  }
  if (totalRuns > followUpBudget.maxTotalRuns) {
    return {
      allowed: false,
      code: "FOLLOWUP_BUDGET_EXCEEDED",
      message: `Follow-up launch total runs (${totalRuns}) exceeds watch followUpBudget.maxTotalRuns (${followUpBudget.maxTotalRuns}).`,
      details: { field: "maxTotalRuns", requested: totalRuns, limit: followUpBudget.maxTotalRuns },
    };
  }
  if (launchConfig.simulations > followUpBudget.maxSimulations) {
    return {
      allowed: false,
      code: "FOLLOWUP_BUDGET_EXCEEDED",
      message: `Follow-up launch simulations (${launchConfig.simulations}) exceeds watch followUpBudget.maxSimulations (${followUpBudget.maxSimulations}).`,
      details: { field: "maxSimulations", requested: launchConfig.simulations, limit: followUpBudget.maxSimulations },
    };
  }
  return { allowed: true };
}

function summarizeProgress(progress) {
  if (!progress || typeof progress !== "object") return null;
  return {
    seriesFound: Boolean(progress.seriesFound),
    seriesPaused: Boolean(progress.seriesPaused),
    manifestIds: progress.manifestIds ?? { train: null, eval: null },
    train: progress.train ?? null,
    evaluation: progress.evaluation ?? null,
    complete: Boolean(progress.complete),
    paused: Boolean(progress.paused),
    canceled: Boolean(progress.canceled),
    progressKey: progress.progressKey ?? null,
    lastActivityAt: progress.lastActivityAt ?? null,
    reason: progress.reason ?? null,
  };
}

async function atomicWriteJson(filePath, data) {
  await mkdir(dirname(filePath), { recursive: true, mode: 0o700 });
  const tempPath = `${filePath}.tmp-${randomUUID()}`;
  const encoded = `${JSON.stringify(data, null, 2)}\n`;
  let handle;
  try {
    handle = await open(tempPath, "wx", 0o600);
    await handle.writeFile(encoded, "utf8");
    await handle.sync();
    await handle.close();
    handle = null;
    await chmod(tempPath, 0o600).catch(() => {});
    await rename(tempPath, filePath);
  } catch (error) {
    if (handle) await handle.close().catch(() => {});
    await unlink(tempPath).catch(() => {});
    throw new SpireError("WATCH_STORE_FAILURE", `Failed to persist watch store (${error.code ?? error.message}).`);
  }
}

export class WatchStore {
  #filePath;
  #state;

  constructor(filePath, state) {
    this.#filePath = filePath;
    this.#state = state;
  }

  static async open(filePath, scope) {
    const normalizedScope = {
      origin: scope.origin,
      room: scope.room,
      admin: scope.admin,
      engineVersion: scope.engineVersion,
    };
    let raw;
    try {
      raw = await readFile(filePath, "utf8");
    } catch (error) {
      if (error.code === "ENOENT") {
        return new WatchStore(filePath, {
          version: WATCH_STORE_VERSION,
          scope: normalizedScope,
          watches: {},
          events: {},
        });
      }
      throw new SpireError("WATCH_STORE_FAILURE", `Cannot read watch store (${error.code ?? error.message}).`);
    }

    let parsed;
    try {
      parsed = JSON.parse(raw);
    } catch {
      throw new SpireError("WATCH_STORE_CORRUPT", "Watch store is not valid JSON.");
    }
    if (!parsed || typeof parsed !== "object" || parsed.version !== WATCH_STORE_VERSION) {
      throw new SpireError("WATCH_STORE_CORRUPT", "Watch store has an unsupported schema version.");
    }
    if (!sameScope(parsed.scope, normalizedScope)) {
      throw new SpireError(
        "SCOPE_MISMATCH",
        "Watch store scope does not match the configured (origin, room, admin, engineVersion).",
      );
    }
    const watches = parsed.watches && typeof parsed.watches === "object" && !Array.isArray(parsed.watches)
      ? parsed.watches
      : {};
    const events = parsed.events && typeof parsed.events === "object" && !Array.isArray(parsed.events)
      ? parsed.events
      : {};
    const store = new WatchStore(filePath, {
      version: WATCH_STORE_VERSION,
      scope: normalizedScope,
      watches,
      events,
    });
    store.resetConnectedStallClocks({ markInterveningDisconnect: true });
    return store;
  }

  resetConnectedStallClocks({ markInterveningDisconnect = false } = {}) {
    for (const watch of Object.values(this.#state.watches)) {
      if (!watch || typeof watch !== "object" || watch.status !== "active") continue;
      const hadPriorActivity = watch.lastPolledAt !== null ||
        watch.lastObservation !== null ||
        watch.connectedObservations > 0 ||
        watch.lastConnectedProgressAt !== null;
      watch.connectedObservations = 0;
      watch.lastConnectedProgressAt = null;
      if (markInterveningDisconnect && hadPriorActivity) {
        watch.interveningDisconnect = true;
      }
    }
  }

  get scope() {
    return { ...this.#state.scope };
  }

  async persist() {
    await atomicWriteJson(this.#filePath, this.#state);
  }

  getWatch(watchId) {
    const entry = this.#state.watches[watchId];
    return entry ? structuredClone(entry) : null;
  }

  getEvent(eventId) {
    const entry = this.#state.events[eventId];
    return entry ? structuredClone(entry) : null;
  }

  listActiveWatches() {
    return Object.values(this.#state.watches)
      .filter((w) => w.status === "active")
      .sort((a, b) => a.createdAt - b.createdAt || a.watchId.localeCompare(b.watchId))
      .map((w) => structuredClone(w));
  }

  listWatches({ status = null, seriesId = null, limit = 50 } = {}) {
    const items = Object.values(this.#state.watches)
      .filter((w) => (!status || w.status === status) && (!seriesId || w.seriesId === seriesId))
      .sort((a, b) => b.updatedAt - a.updatedAt || b.createdAt - a.createdAt || a.watchId.localeCompare(b.watchId));
    const sliced = items.slice(0, limit).map((w) => structuredClone(w));
    return {
      total: items.length,
      returned: sliced.length,
      truncated: items.length > sliced.length,
      watches: sliced,
    };
  }

  listEvents({
    watchId = null,
    status = null,
    kind = null,
    actionableOnly = false,
    pendingOnly = false,
    limit = 50,
  } = {}) {
    const items = Object.values(this.#state.events)
      .filter((e) => {
        if (watchId && e.watchId !== watchId) return false;
        if (status && e.status !== status) return false;
        if (kind && e.kind !== kind) return false;
        if (actionableOnly && !e.actionable) return false;
        if (pendingOnly && e.status !== "pending") return false;
        return true;
      })
      .sort((a, b) => a.createdAt - b.createdAt || a.eventId.localeCompare(b.eventId));
    const sliced = items.slice(0, limit).map((e) => structuredClone(e));
    return {
      total: items.length,
      returned: sliced.length,
      truncated: items.length > sliced.length,
      events: sliced,
    };
  }

  async createWatch({
    watchId = null,
    seriesId,
    round,
    pollIntervalMs = DEFAULT_WATCH_POLL_INTERVAL_MS,
    timeoutMs = DEFAULT_WATCH_TIMEOUT_MS,
    stallMs = DEFAULT_WATCH_STALL_MS,
    mode = "interactive",
    unattendedOptIn = false,
    followUpBudget = null,
    label = null,
    now = Date.now(),
  }) {
    const id = watchId ? validateWatchId(watchId) : generateWatchId(now);
    if (this.#state.watches[id]) {
      throw new SpireError("WATCH_EXISTS", `Watch '${id}' already exists.`, { watchId: id });
    }
    const activeCount = Object.values(this.#state.watches).filter((w) => w.status === "active").length;
    if (activeCount >= MAX_ACTIVE_WATCHES) {
      throw new SpireError(
        "WATCH_LIMIT_EXCEEDED",
        `Active watch count (${activeCount}) reached maximum (${MAX_ACTIVE_WATCHES}). Cancel or wait for existing watches.`,
      );
    }

    const entry = {
      watchId: id,
      scope: this.scope,
      seriesId,
      round,
      label: typeof label === "string" && label.trim() ? label.trim().slice(0, 256) : null,
      mode,
      unattendedOptIn: mode === "unattended" ? Boolean(unattendedOptIn) : false,
      followUpBudget: mode === "unattended" && followUpBudget ? structuredClone(followUpBudget) : null,
      pollIntervalMs,
      timeoutMs,
      stallMs,
      status: "active",
      createdAt: now,
      updatedAt: now,
      deadlineAt: now + timeoutMs,
      completedAt: null,
      lastPolledAt: null,
      lastObservation: null,
      lastProgressKey: null,
      lastProgressAt: null,
      lastConnectedProgressAt: null,
      connectedObservations: 0,
      interveningDisconnect: false,
      lastDisconnectAt: null,
      lastDisconnectReason: null,
      eventIds: [],
    };

    const prev = { ...this.#state.watches };
    this.#state.watches[id] = entry;
    try {
      await this.persist();
    } catch (error) {
      this.#state.watches = prev;
      throw error;
    }
    return structuredClone(entry);
  }

  async cancelWatch(watchId, { now = Date.now(), reason = "Canceled by operator." } = {}) {
    const existing = this.#state.watches[watchId];
    if (!existing) {
      throw new SpireError("WATCH_NOT_FOUND", `Watch '${watchId}' was not found.`, { watchId });
    }
    if (existing.status !== "active") {
      return { canceled: false, watch: structuredClone(existing) };
    }
    const prev = structuredClone(existing);
    existing.status = "watch_canceled";
    existing.completedAt = now;
    existing.updatedAt = now;
    existing.lastDisconnectReason = reason;
    try {
      await this.persist();
    } catch (error) {
      this.#state.watches[watchId] = prev;
      throw error;
    }
    return { canceled: true, watch: structuredClone(existing) };
  }

  #ensureEvent({
    eventId,
    watchId,
    kind,
    actionable,
    seriesId,
    round,
    reason,
    observation = null,
    requestRef = null,
    violation = null,
    now,
  }) {
    if (this.#state.events[eventId]) {
      return { created: false, event: this.#state.events[eventId] };
    }
    const event = {
      eventId,
      watchId: watchId ?? null,
      kind,
      actionable: Boolean(actionable),
      scope: this.scope,
      seriesId: seriesId ?? null,
      round: round ?? null,
      status: "pending",
      reason,
      createdAt: now,
      updatedAt: now,
      observation: observation ? structuredClone(observation) : null,
      requestRef: requestRef ? structuredClone(requestRef) : null,
      violation: violation ? structuredClone(violation) : null,
      decision: null,
    };
    this.#state.events[eventId] = event;
    if (watchId && this.#state.watches[watchId] && !this.#state.watches[watchId].eventIds.includes(eventId)) {
      this.#state.watches[watchId].eventIds.push(eventId);
    }
    return { created: true, event };
  }

  #expireWatch(watch, now) {
    watch.status = "timed_out";
    watch.completedAt = now;
    watch.updatedAt = now;
    const eventId = `evt:${watch.watchId}:watch_timeout`;
    const reason = (watch.interveningDisconnect && watch.lastDisconnectReason && watch.connectedObservations === 0)
      ? `Watch '${watch.watchId}' reached deadline while disconnected (${watch.lastDisconnectReason}).`
      : `Watch '${watch.watchId}' timed out after ${watch.timeoutMs}ms waiting for series '${watch.seriesId}' round ${watch.round}. Last state: ${watch.lastObservation?.progress?.reason ?? "pending"}`;
    const { event } = this.#ensureEvent({
      eventId,
      watchId: watch.watchId,
      kind: "watch_timeout",
      actionable: true,
      seriesId: watch.seriesId,
      round: watch.round,
      reason,
      observation: watch.lastObservation,
      now,
    });
    return event;
  }

  async expireWatchIfDue(watchId, { now = Date.now() } = {}) {
    const watch = this.#state.watches[watchId];
    if (!watch || watch.status !== "active" || now < watch.deadlineAt) {
      return { watch: watch ? structuredClone(watch) : null, event: null, transitioned: false };
    }
    const prevWatch = structuredClone(watch);
    const prevEvents = structuredClone(this.#state.events);
    const emittedEvent = this.#expireWatch(watch, now);
    try {
      await this.persist();
    } catch (error) {
      this.#state.watches[watchId] = prevWatch;
      this.#state.events = prevEvents;
      throw error;
    }
    return {
      watch: structuredClone(watch),
      event: emittedEvent ? structuredClone(emittedEvent) : null,
      transitioned: true,
    };
  }

  async recordWatchObservation(watchId, response, { now = Date.now(), disconnectError = null } = {}) {
    const watch = this.#state.watches[watchId];
    if (!watch || watch.status !== "active") {
      return { watch: watch ? structuredClone(watch) : null, event: null, transitioned: false };
    }
    if (now >= watch.deadlineAt) {
      return await this.expireWatchIfDue(watchId, { now });
    }

    const prevWatch = structuredClone(watch);
    const prevEvents = structuredClone(this.#state.events);
    let emittedEvent = null;
    let transitioned = false;

    watch.lastPolledAt = now;
    watch.updatedAt = now;

    const connected = !disconnectError && response?.ok && isConnectedWatchState(response);

    if (!connected) {
      // A disconnect can NEVER establish a stall or completed work.
      watch.interveningDisconnect = true;
      watch.connectedObservations = 0;
      watch.lastConnectedProgressAt = null;
      watch.lastDisconnectAt = now;
      watch.lastDisconnectReason = disconnectError?.message
        ?? response?.error?.message
        ?? `Swarm connection is ${response?.connection?.state ?? "disconnected"}.`;
    } else {
      const progress = summarizeProgress(response.progress);
      const observedAt = Number.isSafeInteger(response.observedAt) ? response.observedAt : now;
      watch.connectedObservations += 1;
      if (
        progress?.progressKey !== null &&
        (watch.lastProgressKey === null || progress.progressKey !== watch.lastProgressKey)
      ) {
        watch.lastProgressKey = progress.progressKey;
        watch.lastProgressAt = now;
        watch.lastConnectedProgressAt = now;
      } else if (watch.lastConnectedProgressAt === null) {
        // First connected observation after startup or reconnect starts the connected stall window fresh.
        watch.lastConnectedProgressAt = now;
        if (watch.lastProgressAt === null) watch.lastProgressAt = now;
      }

      watch.lastObservation = {
        observedAt,
        recordedAt: now,
        connectionState: response.connection?.state ?? "unknown",
        sync: response.sync ?? null,
        coverage: response.coverage ?? null,
        progress,
      };

      if (progress?.complete) {
        watch.status = "completed";
        watch.completedAt = now;
        transitioned = true;
        const eventId = `evt:${watchId}:round_completed`;
        const { event } = this.#ensureEvent({
          eventId,
          watchId,
          kind: "round_completed",
          actionable: true,
          seriesId: watch.seriesId,
          round: watch.round,
          reason: progress.reason ?? `Series '${watch.seriesId}' round ${watch.round} completed.`,
          observation: watch.lastObservation,
          now,
        });
        emittedEvent = event;
      } else if (progress?.canceled) {
        watch.status = "canceled";
        watch.completedAt = now;
        transitioned = true;
        const eventId = `evt:${watchId}:round_canceled`;
        const { event } = this.#ensureEvent({
          eventId,
          watchId,
          kind: "round_canceled",
          actionable: true,
          seriesId: watch.seriesId,
          round: watch.round,
          reason: progress.reason ?? `Series '${watch.seriesId}' round ${watch.round} was canceled.`,
          observation: watch.lastObservation,
          now,
        });
        emittedEvent = event;
      } else if (progress?.paused) {
        watch.status = "paused";
        watch.completedAt = now;
        transitioned = true;
        const eventId = `evt:${watchId}:round_paused`;
        const { event } = this.#ensureEvent({
          eventId,
          watchId,
          kind: "round_paused",
          actionable: true,
          seriesId: watch.seriesId,
          round: watch.round,
          reason: progress.reason ?? `Series '${watch.seriesId}' round ${watch.round} is paused.`,
          observation: watch.lastObservation,
          now,
        });
        emittedEvent = event;
      } else if (
        watch.stallMs > 0 &&
        watch.stallMs < watch.timeoutMs &&
        watch.connectedObservations >= 2 &&
        watch.lastConnectedProgressAt !== null &&
        (now - watch.lastConnectedProgressAt) >= watch.stallMs
      ) {
        const noProgressMs = now - watch.lastConnectedProgressAt;
        watch.status = "stalled";
        watch.completedAt = now;
        transitioned = true;
        const eventId = `evt:${watchId}:round_stalled`;
        const { event } = this.#ensureEvent({
          eventId,
          watchId,
          kind: "round_stalled",
          actionable: true,
          seriesId: watch.seriesId,
          round: watch.round,
          reason: `No round ${watch.round} progress observed for ${noProgressMs}ms while connected (stall threshold ${watch.stallMs}ms). Last state: ${progress?.reason ?? "pending"}`,
          observation: watch.lastObservation,
          now,
        });
        emittedEvent = event;
      }
    }

    try {
      await this.persist();
    } catch (error) {
      this.#state.watches[watchId] = prevWatch;
      this.#state.events = prevEvents;
      throw error;
    }

    return {
      watch: structuredClone(watch),
      event: emittedEvent ? structuredClone(emittedEvent) : null,
      transitioned,
    };
  }

  async recordBudgetRejection({
    requestId,
    operation,
    seriesId = null,
    violation,
    caveats = null,
    watchId = null,
    now = Date.now(),
  }) {
    const safeRequestId = validateEventId(requestId);
    const eventId = `evt:budget:${safeRequestId}`;
    const existing = this.#state.events[eventId];
    if (existing) {
      return { created: false, event: structuredClone(existing) };
    }
    const prevEvents = structuredClone(this.#state.events);
    const { created, event } = this.#ensureEvent({
      eventId,
      watchId,
      kind: "budget_rejected",
      actionable: true,
      seriesId,
      round: null,
      reason: violation?.message ?? `Controller ${operation} request '${safeRequestId}' exceeded workload budget.`,
      requestRef: {
        requestId: safeRequestId,
        operation,
      },
      violation: {
        ...(violation ?? {}),
        ...(caveats ? { caveats } : {}),
      },
      now,
    });
    try {
      await this.persist();
    } catch (error) {
      this.#state.events = prevEvents;
      throw error;
    }
    return { created, event: structuredClone(event) };
  }

  async recordDecision({
    eventId,
    watchId = null,
    action,
    summary = null,
    recommendation = null,
    launchConfig = null,
    consumerId = null,
    now = Date.now(),
  }) {
    const event = this.#state.events[eventId];
    if (!event) {
      throw new SpireError("EVENT_NOT_FOUND", `Event '${eventId}' was not found.`, { eventId });
    }
    if (!event.actionable) {
      throw new SpireError("EVENT_NOT_ACTIONABLE", `Event '${eventId}' is not actionable.`, { eventId, kind: event.kind });
    }
    if (watchId !== null && watchId !== undefined && event.watchId !== watchId) {
      throw new SpireError(
        "WATCH_MISMATCH",
        `Event '${eventId}' belongs to watch '${event.watchId ?? "none"}', not '${watchId}'.`,
        { eventId, expectedWatchId: event.watchId, providedWatchId: watchId },
      );
    }

    const decisionHash = computeDecisionHash({
      eventId,
      watchId: event.watchId,
      action,
      summary,
      recommendation,
      launchConfig,
    });

    if (event.decision) {
      if (event.decision.decisionHash !== decisionHash) {
        throw new SpireError(
          "DECISION_EXISTS",
          `Event '${eventId}' already has a durable follow-up decision ('${event.decision.action}', state: '${event.decision.executionState}').`,
          {
            eventId,
            watchId: event.watchId,
            existingAction: event.decision.action,
            existingExecutionState: event.decision.executionState,
            launchRequestId: event.decision.launchRequestId ?? null,
          },
        );
      }
      return {
        created: false,
        idempotentReplay: true,
        event: structuredClone(event),
        decision: structuredClone(event.decision),
      };
    }

    const launchRequestId = action === "launch"
      ? deriveFollowUpRequestId(event.watchId ?? "no-watch", event.eventId)
      : null;

    const decision = {
      decisionId: `dec:${eventId}`,
      eventId,
      watchId: event.watchId,
      action,
      decisionHash,
      summary: typeof summary === "string" && summary.trim() ? summary.trim().slice(0, 2048) : null,
      recommendation: recommendation ?? null,
      launchConfig: launchConfig ? structuredClone(launchConfig) : null,
      launchRequestId,
      consumerId: typeof consumerId === "string" && consumerId.trim() ? consumerId.trim().slice(0, 128) : null,
      executionState: action === "launch" ? "pending" : "recorded",
      launchResult: null,
      lastError: null,
      createdAt: now,
      updatedAt: now,
    };

    const prevEvent = structuredClone(event);
    event.decision = decision;
    event.status = action === "launch" ? "uncertain" : "decided";
    event.updatedAt = now;
    try {
      await this.persist();
    } catch (error) {
      this.#state.events[eventId] = prevEvent;
      throw error;
    }

    return {
      created: true,
      idempotentReplay: false,
      event: structuredClone(event),
      decision: structuredClone(decision),
    };
  }

  async updateDecisionExecution(eventId, { executionState, launchResult = undefined, lastError = undefined, now = Date.now() }) {
    const event = this.#state.events[eventId];
    if (!event || !event.decision) {
      throw new SpireError("EVENT_NOT_FOUND", `Decision for event '${eventId}' was not found.`, { eventId });
    }
    const prevEvent = structuredClone(event);
    event.decision.executionState = executionState;
    if (launchResult !== undefined) event.decision.launchResult = launchResult ? structuredClone(launchResult) : null;
    if (lastError !== undefined) event.decision.lastError = lastError ? structuredClone(lastError) : null;
    event.decision.updatedAt = now;
    if (executionState === "executed") event.status = "executed";
    else if (executionState === "uncertain" || executionState === "pending") event.status = "uncertain";
    else event.status = "decided";
    event.updatedAt = now;

    try {
      await this.persist();
    } catch (error) {
      this.#state.events[eventId] = prevEvent;
      throw error;
    }
    return {
      event: structuredClone(event),
      decision: structuredClone(event.decision),
    };
  }
}

export async function pollActiveWatch({
  watchStore,
  watch,
  queryRoundProgress,
  isReady = true,
  unavailableReason = null,
  now = () => Date.now(),
  maxPollTimeoutMs = MAX_WATCH_POLL_TIMEOUT_MS,
}) {
  const startNow = now();
  if (startNow >= watch.deadlineAt) {
    return await watchStore.expireWatchIfDue(watch.watchId, { now: startNow });
  }
  if (watch.lastPolledAt != null && (startNow - watch.lastPolledAt) < watch.pollIntervalMs) {
    return { watch, event: null, transitioned: false, skipped: true };
  }
  if (!isReady) {
    return await watchStore.recordWatchObservation(watch.watchId, null, {
      now: startNow,
      disconnectError: new Error(unavailableReason ?? "Daemon browser is unavailable."),
    });
  }

  const remainingMs = watch.deadlineAt - startNow;
  const pollTimeoutMs = Math.max(1, Math.min(maxPollTimeoutMs, remainingMs));
  let response = null;
  let disconnectError = null;
  let deadlineTimer = null;
  let timedOutAtDeadline = false;

  try {
    const queryPromise = Promise.resolve().then(() => queryRoundProgress(
      { seriesId: watch.seriesId, round: watch.round },
      { timeoutMs: pollTimeoutMs, remainingMs, deadlineAt: watch.deadlineAt },
    ));
    // Prevent unhandled rejection if the deadline timer wins before queryPromise settles.
    queryPromise.catch(() => {});

    const deadlinePromise = new Promise((resolve) => {
      deadlineTimer = setTimeout(() => {
        timedOutAtDeadline = true;
        resolve({ __watchTimedOut: true });
      }, remainingMs);
      deadlineTimer.unref?.();
    });

    const raced = await Promise.race([queryPromise, deadlinePromise]);
    clearTimeout(deadlineTimer);
    deadlineTimer = null;

    if (timedOutAtDeadline || raced?.__watchTimedOut) {
      return await watchStore.expireWatchIfDue(watch.watchId, { now: Math.max(now(), watch.deadlineAt) });
    }
    response = raced;
  } catch (error) {
    if (deadlineTimer !== null) {
      clearTimeout(deadlineTimer);
      deadlineTimer = null;
    }
    disconnectError = error;
  }

  const finishNow = now();
  const isTimeoutError = disconnectError?.code === "BROWSER_TIMEOUT" ||
    disconnectError?.code === "REQUEST_TIMEOUT" ||
    response?.error?.code === "BROWSER_TIMEOUT" ||
    response?.error?.code === "REQUEST_TIMEOUT";
  if (
    finishNow >= watch.deadlineAt ||
    (isTimeoutError && remainingMs <= maxPollTimeoutMs)
  ) {
    return await watchStore.expireWatchIfDue(watch.watchId, { now: Math.max(finishNow, watch.deadlineAt) });
  }

  return await watchStore.recordWatchObservation(watch.watchId, response, {
    now: finishNow,
    disconnectError,
  });
}
