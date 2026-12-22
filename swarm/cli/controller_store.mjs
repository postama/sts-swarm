import { createHash, randomUUID } from "node:crypto";
import { chmod, mkdir, open, readFile, rename, unlink } from "node:fs/promises";
import { dirname } from "node:path";
import { roundId } from "../web/protocol.mjs";
import { SpireError } from "./config.mjs";

export const CONTROLLER_STORE_VERSION = 1;
const REQUEST_ID_RE = /^[A-Za-z0-9_.:-]{1,128}$/;

export function validateRequestId(raw) {
  if (typeof raw !== "string" || !REQUEST_ID_RE.test(raw.trim())) {
    throw new SpireError(
      "BAD_ARGS",
      "requestId must be 1-128 characters using letters, digits, hyphens, underscores, dots, or colons.",
    );
  }
  return raw.trim();
}

function canonicalStringify(value) {
  if (value === null || typeof value !== "object") return JSON.stringify(value);
  if (Array.isArray(value)) return `[${value.map((item) => canonicalStringify(item)).join(",")}]`;
  const keys = Object.keys(value).sort();
  return `{${keys.map((k) => `${JSON.stringify(k)}:${canonicalStringify(value[k])}`).join(",")}}`;
}

export function computeLaunchRequestHash(scope, normalizedConfig) {
  const payload = {
    scope: {
      origin: scope.origin,
      room: scope.room,
      admin: scope.admin,
      engineVersion: scope.engineVersion,
    },
    config: normalizedConfig,
  };
  return createHash("sha256").update(canonicalStringify(payload)).digest("hex");
}

export function computeMutationRequestHash(scope, kind, normalizedArgs) {
  const payload = {
    kind,
    scope: {
      origin: scope.origin,
      room: scope.room,
      admin: scope.admin,
      engineVersion: scope.engineVersion,
    },
    args: normalizedArgs,
  };
  return createHash("sha256").update(canonicalStringify(payload)).digest("hex");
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
    throw new SpireError("JOURNAL_FAILURE", `Failed to persist controller state journal (${error.code ?? error.message}).`);
  }
}

export class ControllerStore {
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
        const fresh = {
          version: CONTROLLER_STORE_VERSION,
          scope: normalizedScope,
          authorizedSeries: [],
          pausedSeries: {},
          requests: {},
        };
        return new ControllerStore(filePath, fresh);
      }
      throw new SpireError("JOURNAL_FAILURE", `Cannot read controller state journal (${error.code ?? error.message}).`);
    }

    let parsed;
    try {
      parsed = JSON.parse(raw);
    } catch {
      throw new SpireError("JOURNAL_CORRUPT", "Controller state journal is not valid JSON.");
    }
    if (!parsed || typeof parsed !== "object" || parsed.version !== CONTROLLER_STORE_VERSION) {
      throw new SpireError("JOURNAL_CORRUPT", "Controller state journal has an unsupported schema version.");
    }
    if (!sameScope(parsed.scope, normalizedScope)) {
      throw new SpireError(
        "SCOPE_MISMATCH",
        "Controller state journal scope does not match the configured (origin, room, admin, engineVersion).",
      );
    }
    const authorizedSeries = Array.isArray(parsed.authorizedSeries)
      ? [...new Set(parsed.authorizedSeries.filter((id) => typeof id === "string" && id.length > 0))].sort()
      : [];
    const pausedSeries = parsed.pausedSeries && typeof parsed.pausedSeries === "object" && !Array.isArray(parsed.pausedSeries)
      ? parsed.pausedSeries
      : {};
    const requests = parsed.requests && typeof parsed.requests === "object" && !Array.isArray(parsed.requests)
      ? parsed.requests
      : {};
    return new ControllerStore(filePath, {
      version: CONTROLLER_STORE_VERSION,
      scope: normalizedScope,
      authorizedSeries,
      pausedSeries,
      requests,
    });
  }

  get scope() {
    return { ...this.#state.scope };
  }

  get authorizedSeries() {
    return [...this.#state.authorizedSeries];
  }

  get pausedSeriesIds() {
    return Object.keys(this.#state.pausedSeries).sort();
  }

  getPausedSeries() {
    return structuredClone(this.#state.pausedSeries);
  }

  getSeriesHold(seriesId) {
    const hold = this.#state.pausedSeries[seriesId];
    return hold ? structuredClone(hold) : null;
  }

  getRequest(requestId) {
    const entry = this.#state.requests[requestId];
    return entry ? structuredClone(entry) : null;
  }

  listRequests() {
    return Object.values(this.#state.requests).map((entry) => structuredClone(entry));
  }

  activePendingReservations() {
    return Object.values(this.#state.requests)
      .filter((entry) => {
        const kind = entry.kind ?? "launch";
        if (kind !== "launch" && kind !== "extend") return false;
        return entry.state === "pending_intent" || entry.state === "signed_local";
      })
      .map((entry) => structuredClone(entry));
  }

  activePendingMutations() {
    return Object.values(this.#state.requests)
      .filter((entry) => entry.state === "pending_intent" || entry.state === "signed_local" || entry.state === "partial")
      .map((entry) => structuredClone(entry));
  }

  async persist({ faultHook } = {}) {
    if (faultHook === "journal_write_fail") {
      throw new SpireError("JOURNAL_FAILURE", "Injected controller journal write failure.");
    }
    await atomicWriteJson(this.#filePath, this.#state);
  }

  async recordIntent({
    requestId,
    seriesId,
    normalizedRequest,
    requestHash,
    reservation,
    now = Date.now(),
    faultHook,
  }) {
    const existing = this.#state.requests[requestId];
    if (existing) {
      if ((existing.kind ?? "launch") !== "launch" || existing.requestHash !== requestHash || !sameScope(existing.scope, this.#state.scope)) {
        throw new SpireError(
          "REQUEST_CONFLICT",
          `Request ID '${requestId}' was already used with a different operation, configuration, or scope.`,
          { requestId, existingKind: existing.kind ?? "launch", existingSeriesId: existing.seriesId, existingState: existing.state },
        );
      }
      return { created: false, entry: structuredClone(existing) };
    }

    const entry = {
      requestId,
      kind: "launch",
      seriesId,
      manifestId: roundId(seriesId, 1),
      scope: this.scope,
      requestHash,
      normalizedRequest: structuredClone(normalizedRequest),
      reservation: structuredClone(reservation),
      state: "pending_intent",
      signedManifest: null,
      durableLocal: false,
      remoteReceipt: null,
      lastError: null,
      createdAt: now,
      updatedAt: now,
    };

    const prevRequests = { ...this.#state.requests };
    const prevAuthorized = [...this.#state.authorizedSeries];
    this.#state.requests[requestId] = entry;
    if (!this.#state.authorizedSeries.includes(seriesId)) {
      this.#state.authorizedSeries = [...this.#state.authorizedSeries, seriesId].sort();
    }
    try {
      await this.persist({ faultHook });
    } catch (error) {
      this.#state.requests = prevRequests;
      this.#state.authorizedSeries = prevAuthorized;
      throw error;
    }
    return { created: true, entry: structuredClone(entry) };
  }

  async updateRequest(requestId, patch, { releaseAuthorization = false, now = Date.now(), faultHook } = {}) {
    const existing = this.#state.requests[requestId];
    if (!existing) {
      throw new SpireError("INTERNAL_ERROR", `Unknown launch request '${requestId}'.`);
    }
    const prevEntry = structuredClone(existing);
    const prevAuthorized = [...this.#state.authorizedSeries];
    this.#state.requests[requestId] = {
      ...existing,
      ...patch,
      updatedAt: now,
    };
    if (releaseAuthorization) {
      this.#state.authorizedSeries = this.#state.authorizedSeries.filter((id) => id !== existing.seriesId);
    } else if (patch.state === "published" && !this.#state.authorizedSeries.includes(existing.seriesId)) {
      this.#state.authorizedSeries = [...this.#state.authorizedSeries, existing.seriesId].sort();
    }
    try {
      await this.persist({ faultHook });
    } catch (error) {
      this.#state.requests[requestId] = prevEntry;
      this.#state.authorizedSeries = prevAuthorized;
      throw error;
    }
    return structuredClone(this.#state.requests[requestId]);
  }

  async recordMutationIntent({
    requestId,
    kind,
    seriesId,
    target,
    normalizedRequest,
    requestHash,
    reservation = null,
    seriesHold = null,
    now = Date.now(),
    faultHook,
  }) {
    const existing = this.#state.requests[requestId];
    if (existing) {
      if ((existing.kind ?? "launch") !== kind || existing.requestHash !== requestHash || !sameScope(existing.scope, this.#state.scope)) {
        throw new SpireError(
          "REQUEST_CONFLICT",
          `Request ID '${requestId}' was already used with a different operation, arguments, or scope.`,
          {
            requestId,
            existingKind: existing.kind ?? "launch",
            existingSeriesId: existing.seriesId,
            existingState: existing.state,
          },
        );
      }
      return { created: false, entry: structuredClone(existing) };
    }

    const entry = {
      requestId,
      kind,
      seriesId,
      manifestId: target?.manifestId ?? null,
      target: structuredClone(target),
      scope: this.scope,
      requestHash,
      normalizedRequest: structuredClone(normalizedRequest),
      reservation: reservation ? structuredClone(reservation) : null,
      state: "pending_intent",
      signedManifest: null,
      signedRevisions: [],
      durableLocal: false,
      remoteReceipt: null,
      lastError: null,
      createdAt: now,
      updatedAt: now,
    };

    const prevRequests = { ...this.#state.requests };
    const prevPaused = structuredClone(this.#state.pausedSeries);
    this.#state.requests[requestId] = entry;
    if (seriesHold) {
      this.#state.pausedSeries[seriesId] = structuredClone(seriesHold);
    }
    try {
      await this.persist({ faultHook });
    } catch (error) {
      this.#state.requests = prevRequests;
      this.#state.pausedSeries = prevPaused;
      throw error;
    }
    return { created: true, entry: structuredClone(entry) };
  }

  async setSeriesHold(seriesId, hold, { faultHook } = {}) {
    const prevPaused = structuredClone(this.#state.pausedSeries);
    this.#state.pausedSeries[seriesId] = structuredClone(hold);
    try {
      await this.persist({ faultHook });
    } catch (error) {
      this.#state.pausedSeries = prevPaused;
      throw error;
    }
    return structuredClone(this.#state.pausedSeries[seriesId]);
  }

  async clearSeriesHold(seriesId, { faultHook } = {}) {
    if (!Object.hasOwn(this.#state.pausedSeries, seriesId)) return false;
    const prevPaused = structuredClone(this.#state.pausedSeries);
    delete this.#state.pausedSeries[seriesId];
    try {
      await this.persist({ faultHook });
    } catch (error) {
      this.#state.pausedSeries = prevPaused;
      throw error;
    }
    return true;
  }
}
