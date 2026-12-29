import { createHash, randomBytes } from "node:crypto";
import { readFile } from "node:fs/promises";
import { atomicWriteJson } from "./atomic_json.mjs";
import { SpireError } from "./config.mjs";
import { stableJsonStringify } from "../ui/src/stable_json.js";

const WATCH_STORE_VERSION = 1;
const DEFAULT_WATCH_TIMEOUT_MS = 300_000;
export const MIN_WATCH_TIMEOUT_MS = 1_000;
export const MAX_WATCH_TIMEOUT_MS = 86_400_000;
export const MAX_WATCH_LIST_LIMIT = 100;
export const MAX_EVENT_LIST_LIMIT = 100;
const MAX_ACTIVE_WATCHES = 32;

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

function generateWatchId(now = Date.now()) {
  return `watch-${now}-${randomBytes(4).toString("hex")}`;
}

function deriveFollowUpRequestId(watchId, eventId) {
  const digest = createHash("sha256").update(`${watchId}:${eventId}`).digest("hex").slice(0, 24);
  return `followup-${digest}`;
}

function decisionHash({ eventId, watchId, action, summary, recommendation, launchConfig }) {
  return createHash("sha256")
    .update(stableJsonStringify({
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

export class WatchLedger {
  #filePath;
  #state;
  #queue = Promise.resolve();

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
        return new WatchLedger(filePath, {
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
    const store = new WatchLedger(filePath, {
      version: WATCH_STORE_VERSION,
      scope: normalizedScope,
      watches,
      events,
    });
      return store;
  }

  get scope() {
    return { ...this.#state.scope };
  }

  #enqueue(operation) {
    const result = this.#queue.then(operation);
    this.#queue = result.catch(() => {});
    return result;
  }

  flush() {
    return this.#queue;
  }

  async persist() {
    await atomicWriteJson(this.#filePath, this.#state, "WATCH_STORE_FAILURE", "Failed to persist watch store");
  }

  removeWatch(...args) { return this.#enqueue(() => this.#removeWatch(...args)); }
  createWatch(...args) { return this.#enqueue(() => this.#createWatch(...args)); }
  cancelWatch(...args) { return this.#enqueue(() => this.#cancelWatch(...args)); }
  applyAuthoritativeWatch(...args) { return this.#enqueue(() => this.#applyAuthoritativeWatch(...args)); }
  markDisconnected(...args) { return this.#enqueue(() => this.#markDisconnected(...args)); }
  recordBudgetRejection(...args) { return this.#enqueue(() => this.#recordBudgetRejection(...args)); }
  recordDecision(...args) { return this.#enqueue(() => this.#recordDecision(...args)); }
  updateDecisionExecution(...args) { return this.#enqueue(() => this.#updateDecisionExecution(...args)); }

  async #removeWatch(watchId) {
    const prev = this.#state.watches[watchId];
    delete this.#state.watches[watchId];
    try {
      await this.persist();
    } catch (error) {
      if (prev) this.#state.watches[watchId] = prev;
      throw error;
    }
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

  async #createWatch({
    watchId = null,
    seriesId,
    round,
    timeoutMs = DEFAULT_WATCH_TIMEOUT_MS,
    stallMs = 30_000,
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
      timeoutMs,
      stallMs,
      status: "active",
      createdAt: now,
      updatedAt: now,
      deadlineAt: now + timeoutMs,
      completedAt: null,
      lastObservation: null,
      lastProgressKey: null,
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

  async #cancelWatch(watchId, { now = Date.now(), reason = "Canceled by operator." } = {}) {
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

  async #applyAuthoritativeWatch(snapshot, { settled = false, statusPayload = null, now = Date.now() } = {}) {
    const watch = this.#state.watches[snapshot?.id];
    if (!watch || watch.status !== "active") return { watch: watch ? structuredClone(watch) : null, event: null, transitioned: false };
    const prevWatch = structuredClone(watch);
    const prevEvents = structuredClone(this.#state.events);
    watch.updatedAt = now;
    watch.interveningDisconnect = snapshot.interveningDisconnect ?? watch.interveningDisconnect;
    const observationIsNew = snapshot.lastObservation && snapshot.lastObservationAt != null &&
      (watch.lastObservation == null || snapshot.lastObservationAt > watch.lastObservation.observedAt ||
        (snapshot.lastObservationAt === watch.lastObservation.observedAt &&
          (snapshot.lastObservation.progressKey !== watch.lastObservation.progress?.progressKey ||
            snapshot.lastObservation.complete !== watch.lastObservation.progress?.complete)));
    if (observationIsNew) {
      const raw = snapshot.lastObservation;
      watch.lastObservation = {
        observedAt: snapshot.lastObservationAt,
        recordedAt: now,
        connectionState: snapshot.lastObservationConnectivity ?? "unknown",
        sync: statusPayload?.sync ?? null,
        coverage: statusPayload?.coverage ?? null,
        progress: structuredClone(raw.progress ?? raw),
      };
    }
    if (snapshot.lastDisconnectAt != null) watch.lastDisconnectAt = snapshot.lastDisconnectAt;
    if (snapshot.lastDisconnectReason != null) watch.lastDisconnectReason = snapshot.lastDisconnectReason;
    watch.lastProgressKey = snapshot.lastProgressKey ?? watch.lastProgressKey;
    const terminalStatus = snapshot.status;
    let emittedEvent = null;
    if (settled && terminalStatus && terminalStatus !== "active") {
      watch.status = terminalStatus;
      watch.completedAt = now;
      const kinds = { completed: "round_completed", stalled: "round_stalled", paused: "round_paused", canceled: "round_canceled", timed_out: "watch_timeout" };
      const kind = kinds[terminalStatus];
      if (kind) {
        const eventId = `evt:${watch.watchId}:${kind}`;
        const progress = snapshot.progress ?? snapshot.lastObservation?.progress;
        const { event } = this.#ensureEvent({ eventId, watchId: watch.watchId, kind, actionable: true,
          seriesId: watch.seriesId, round: watch.round,
          reason: snapshot.reason ?? progress?.reason ?? `Series '${watch.seriesId}' round ${watch.round} ${terminalStatus}.`,
          observation: watch.lastObservation, now });
        emittedEvent = event;
      }
    }
    try { await this.persist(); } catch (error) {
      this.#state.watches[watch.watchId] = prevWatch; this.#state.events = prevEvents; throw error;
    }
    return { watch: structuredClone(watch), event: emittedEvent ? structuredClone(emittedEvent) : null, transitioned: Boolean(emittedEvent) };
  }

  async #markDisconnected(reason, { now = Date.now() } = {}) {
    let changed = false;
    for (const watch of Object.values(this.#state.watches)) {
      if (watch.status !== "active") continue;
      const hadPriorActivity = Boolean(watch.lastObservation || watch.lastProgressKey || watch.lastDisconnectAt);
      if (!hadPriorActivity) continue;
      watch.interveningDisconnect = true;
      watch.lastDisconnectAt = now;
      watch.lastDisconnectReason = reason;
      watch.updatedAt = now;
      changed = true;
    }
    if (changed) await this.persist();
  }

  async #recordBudgetRejection({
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

  async #recordDecision({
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

    const hash = decisionHash({
      eventId,
      watchId: event.watchId,
      action,
      summary,
      recommendation,
      launchConfig,
    });

    if (event.decision) {
      if (event.decision.decisionHash !== hash) {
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
      decisionHash: hash,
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

  async #updateDecisionExecution(eventId, { executionState, launchResult = undefined, lastError = undefined, now = Date.now() }) {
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
