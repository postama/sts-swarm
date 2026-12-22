import { validRoom } from "../../web/protocol.mjs";

export const observerSchemaVersion = 1;
export const observerMethods = Object.freeze(["init", "status", "replica", "loadAnalytics", "close"]);

const allowedConfigKeys = new Set(["room", "admin", "engineVersion", "signaling", "ice", "invite"]);
const hex64 = /^[0-9a-f]{64}$/;

export function sanitizeObserverMessage(message, secretToken = null) {
  let text = typeof message === "string" ? message : String(message ?? "");
  if (secretToken) text = text.split(secretToken).join("[redacted]");
  return text.replace(/([?&]invite=)[^&\s#]+/gi, "$1[redacted]");
}

export function validateObserverConfig(config) {
  if (!config || typeof config !== "object" || Array.isArray(config)) {
    throw new Error("Observer configuration must be a plain object.");
  }
  const unknown = Object.keys(config).filter((key) => !allowedConfigKeys.has(key));
  if (unknown.length) {
    throw new Error(`Unexpected observer configuration keys: ${unknown.sort().join(", ")}.`);
  }
  const room = typeof config.room === "string" ? config.room.trim() : "";
  if (!room) throw new Error("Observer requires a room name.");
  if (!validRoom(room)) {
    throw new Error("Observer room must use 1-64 letters, digits, hyphens, or underscores.");
  }
  const admin = typeof config.admin === "string" ? config.admin.trim() : "";
  if (!hex64.test(admin)) {
    throw new Error("Observer requires the swarm's Ed25519 public key (64 lowercase hex digits).");
  }
  const engineVersion = typeof config.engineVersion === "string" ? config.engineVersion.trim() : "";
  if (!hex64.test(engineVersion)) {
    throw new Error("Observer requires an expected engine version (64 lowercase hex digits).");
  }

  let signaling;
  if (config.signaling !== undefined) {
    if (typeof config.signaling !== "string" || !config.signaling.trim()) {
      throw new Error("Observer signaling URL must be a ws:// or wss:// URL.");
    }
    let parsed;
    try {
      parsed = new URL(config.signaling);
    } catch {
      throw new Error("Observer signaling URL must be a valid ws:// or wss:// URL.");
    }
    if (!["ws:", "wss:"].includes(parsed.protocol) || parsed.username || parsed.password) {
      throw new Error("Observer signaling URL must be a ws:// or wss:// URL without embedded credentials.");
    }
    signaling = config.signaling.trim();
  }

  let ice = "";
  if (config.ice !== undefined) {
    if (typeof config.ice !== "string") {
      throw new Error("Observer ice configuration must be a JSON array string.");
    }
    if (config.ice.trim()) {
      let parsed;
      try {
        parsed = JSON.parse(config.ice);
      } catch {
        throw new Error("Observer ice configuration must be a valid JSON array string.");
      }
      if (!Array.isArray(parsed)) {
        throw new Error("Observer ice configuration must be a JSON array.");
      }
    }
    ice = config.ice;
  }

  let invite;
  if (config.invite !== undefined && config.invite !== null) {
    if (typeof config.invite !== "string" || !config.invite.trim() || /\s/.test(config.invite)) {
      throw new Error("Observer invite must be a non-empty token string.");
    }
    invite = config.invite;
  }

  return {
    room,
    admin,
    engineVersion,
    ...(signaling !== undefined ? { signaling } : {}),
    ice,
    ...(invite !== undefined ? { invite } : {}),
  };
}

function plainCopy(value) {
  return JSON.parse(JSON.stringify(value));
}

export function createObserverAdapter({ createSession, now = () => Date.now() }) {
  let session;
  let initialized = false;
  let initializing = false;
  let closed = false;
  let expectedEngineVersion = null;
  let secretToken = null;
  let lastError = "";

  function ensureSession() {
    if (!session) session = createSession(() => {}, { mode: "observer" });
    return session;
  }

  function buildStatus() {
    const snap = session?.snapshot();
    const rawError = snap?.error || (snap?.locked ? "Private room admission was rejected." : lastError);
    return plainCopy({
      schemaVersion: observerSchemaVersion,
      mode: "observer",
      observedAt: now(),
      initialized,
      closed,
      peerId: snap?.peerId ?? null,
      room: initialized ? (snap?.room ?? null) : null,
      publicKey: snap?.publicKey ?? null,
      engineVersion: snap?.engineVersion ?? null,
      expectedEngineVersion: expectedEngineVersion ?? snap?.expectedEngineVersion ?? null,
      runtime: snap?.runtime ?? "control_plane",
      workers: snap?.workers ?? 0,
      canSign: Boolean(snap?.canSign),
      hasBackup: Boolean(snap?.hasBackup),
      otpReady: Boolean(snap?.otpReady),
      controlFailed: Boolean(snap?.controlFailed),
      error: sanitizeObserverMessage(rawError, secretToken),
      connection: {
        relayAdmitted: Boolean(snap?.joined),
        connecting: Boolean(snap?.connecting),
        admissionRejected: Boolean(snap?.locked),
        readyPeerCount: snap?.connected ?? 0,
        readyPeers: [...(snap?.readyPeers ?? [])],
        applyingSync: Boolean(snap?.applyingSync),
        receivedSyncBatches: snap?.sync?.receivedBatches ?? 0,
        lastSyncBatchAt: snap?.sync?.lastBatchAt ?? null,
        engineMismatch: Boolean(snap?.engineMismatch),
        source: snap?.source ?? "stale/store-only",
      },
      replica: {
        experimentCount: snap?.experiments?.length ?? 0,
        learnedModelCount: snap?.learnedModels?.length ?? 0,
        localStorageStatus: snap?.localStorageStatus ?? "",
      },
    });
  }

  async function init(config) {
    if (closed) throw new Error("Observer session is closed.");
    if (initialized || initializing) throw new Error("Observer session is already initialized.");
    const validated = validateObserverConfig(config);
    initializing = true;
    expectedEngineVersion = validated.engineVersion;
    secretToken = validated.invite ?? null;
    lastError = "";
    try {
      const target = ensureSession();
      await target.connect(validated);
      initialized = true;
      return buildStatus();
    } catch (reason) {
      const message = sanitizeObserverMessage(reason?.message ?? "Observer initialization failed.", secretToken);
      lastError = message;
      throw new Error(message);
    } finally {
      initializing = false;
    }
  }

  function status() {
    return buildStatus();
  }

  function replica() {
    if (closed) throw new Error("Observer session is closed.");
    if (!initialized || !session) throw new Error("Observer session is not initialized.");
    const snap = session.snapshot();
    return plainCopy({
      schemaVersion: observerSchemaVersion,
      observedAt: now(),
      room: snap.room,
      publicKey: snap.publicKey ?? null,
      engineVersion: snap.engineVersion ?? null,
      connection: {
        relayAdmitted: Boolean(snap.joined),
        admissionRejected: Boolean(snap.locked),
        readyPeerCount: snap.connected ?? 0,
        applyingSync: Boolean(snap.applyingSync),
        receivedSyncBatches: snap.sync?.receivedBatches ?? 0,
        lastSyncBatchAt: snap.sync?.lastBatchAt ?? null,
      },
      experiments: (snap.experiments ?? []).map(({ manifest, lifecycle, results, training, leaseCount }) => ({
        manifest,
        lifecycle,
        results,
        training: training ?? null,
        leaseCount,
      })),
      learnedModels: snap.learnedModels ?? [],
      finalPanels: snap.finalPanels ?? {},
      finalConflicts: snap.finalConflicts ?? {},
    });
  }

  async function loadAnalytics(digest) {
    if (closed) throw new Error("Observer session is closed.");
    if (!initialized || !session) throw new Error("Observer session is not initialized.");
    if (typeof digest !== "string" || !hex64.test(digest)) {
      throw new Error("Analytics digest must be 64 lowercase hex digits.");
    }
    try {
      return plainCopy(await session.loadAnalytics(digest));
    } catch (reason) {
      throw new Error(sanitizeObserverMessage(reason?.message ?? "Analytics unavailable.", secretToken));
    }
  }

  function close() {
    if (closed) return { closed: true };
    closed = true;
    initialized = false;
    session?.close?.();
    secretToken = null;
    return { closed: true };
  }

  return Object.freeze({ init, status, replica, loadAnalytics, close });
}
