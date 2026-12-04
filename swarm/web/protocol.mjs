export const protocolVersion = 2;
export const maxLeaseMs = 15_000;
const maxChunks = 1024;
const statuses = ["active", "paused", "canceled"];

const fields = {
  hello: ["peer_id", "runtime", "workers", "engine_version"],
  manifest: ["id", "workload", "start_seed", "chunk_size", "chunk_count", "engine_version"],
  claim: ["manifest_id", "chunk_index", "peer_id", "expires_at"],
  result: ["manifest_id", "chunk_index", "peer_id", "digest", "summary"],
  lifecycle: ["manifest_id", "status", "revision"],
  sync: ["manifests"],
  sync_done: [],
};
const summaryFields = ["count", "wins", "losses", "truncated", "hp", "decisions", "act_ii", "act_iii"];
const identifier = (value) => typeof value === "string" && /^[A-Za-z0-9_.:-]{1,128}(?![\s\S])/.test(value);
const nonnegative = (value) => Number.isSafeInteger(value) && value >= 0;
const positive = (value) => nonnegative(value) && value > 0;

function hasFields(value, keys) {
  return value !== null && typeof value === "object" &&
    Object.keys(value).length === keys.length && keys.every((key) => Object.hasOwn(value, key));
}

const validFields = {
  hello: (m) => identifier(m.peer_id) && identifier(m.runtime) && positive(m.workers) &&
    identifier(m.engine_version),
  manifest: (m) => identifier(m.id) && ["combat", "run"].includes(m.workload) &&
    nonnegative(m.start_seed) && positive(m.chunk_size) && positive(m.chunk_count) && m.chunk_count <= maxChunks &&
    identifier(m.engine_version) && BigInt(m.start_seed) + BigInt(m.chunk_size) * BigInt(m.chunk_count) - 1n <=
      BigInt(Number.MAX_SAFE_INTEGER),
  claim: (m) => validChunkFields(m) && positive(m.expires_at),
  result: (m) => validChunkFields(m) && typeof m.digest === "string" && /^[0-9a-f]{64}(?![\s\S])/.test(m.digest) &&
    hasFields(m.summary, summaryFields) && summaryFields.every((key) => nonnegative(m.summary[key])),
  lifecycle: (m) => identifier(m.manifest_id) && validLifecycle(m),
  sync_done: () => true,
  sync: (m) => m.manifests !== null && typeof m.manifests === "object" && !Array.isArray(m.manifests) &&
    Object.entries(m.manifests).every(([id, entry]) => identifier(id) &&
      hasFields(entry, ["status", "revision", "completed"]) && validLifecycle(entry) &&
      typeof entry.completed === "string" && entry.completed.length <= maxChunks / 4 &&
      /^(?:[0-9a-f]{2})+(?![\s\S])/.test(entry.completed)),
};

function validLifecycle(message) {
  return statuses.includes(message.status) && nonnegative(message.revision);
}

export function compareLifecycle(left, right) {
  return left.revision - right.revision || statuses.indexOf(left.status) - statuses.indexOf(right.status);
}

export function sameManifest(left, right) {
  return [...fields.manifest, "type", "protocol_version"].every((key) => left[key] === right[key]);
}

export function sameSummary(left, right) {
  return summaryFields.every((key) => left[key] === right[key]);
}

function validChunkFields(m) {
  return identifier(m.manifest_id) && nonnegative(m.chunk_index) && identifier(m.peer_id);
}

function validate(message) {
  if (message && Object.hasOwn(message, "protocol_version") &&
      message.protocol_version !== protocolVersion) {
    throw new Error("version_mismatch");
  }
  const type = message?.type;
  if (!message || message.protocol_version !== protocolVersion || typeof type !== "string" || !Object.hasOwn(fields, type) ||
      !hasFields(message, ["type", "protocol_version", ...fields[type]]) || !validFields[type](message)) {
    throw new Error("invalid_message");
  }
  return message;
}

export function wireMessage(type, body) {
  return validate({ ...body, type, protocol_version: protocolVersion });
}

export function encode(message) {
  return JSON.stringify(validate(message));
}

export function decode(json) {
  return validate(JSON.parse(json));
}

export class ManifestState {
  #leases = new Map();
  #lifecycle;
  results = new Map();

  constructor(manifest) {
    this.manifest = validate(manifest);
    if (manifest.type !== "manifest") throw new Error("invalid_message");
    Object.freeze(manifest);
    this.#lifecycle = wireMessage("lifecycle", { manifest_id: manifest.id, status: "active", revision: 0 });
  }

  #chunk(message, type) {
    validate(message);
    if (message.type !== type) throw new Error("invalid_message");
    if (message.manifest_id !== this.manifest.id) throw new Error("wrong_manifest");
    if (message.chunk_index >= this.manifest.chunk_count) throw new Error("invalid_chunk");
    return message.chunk_index;
  }

  get lifecycle() {
    return this.#lifecycle;
  }

  updateLifecycle(message) {
    validate(message);
    if (message.type !== "lifecycle") throw new Error("invalid_message");
    if (message.manifest_id !== this.manifest.id) throw new Error("wrong_manifest");
    if (compareLifecycle(message, this.#lifecycle) <= 0) return false;
    this.#lifecycle = Object.freeze(message);
    return true;
  }

  leases(now) {
    return [...this.#leases.values()].filter((claim) => claim.expires_at > now);
  }

  available(index, now) {
    return !this.results.has(index) && (this.#leases.get(index)?.expires_at ?? now) <= now;
  }

  claim(message, now) {
    const index = this.#chunk(message, "claim");
    if (this.results.has(index) || message.expires_at <= now ||
        message.expires_at > now + maxLeaseMs ||
        message.expires_at <= (this.#leases.get(index)?.expires_at ?? 0)) return false;
    this.#leases.set(index, Object.freeze(message));
    return true;
  }

  acceptResult(message) {
    const index = this.#chunk(message, "result");
    const prior = this.results.get(index);
    if (prior) {
      if (prior.digest !== message.digest) throw new Error("digest_conflict");
      if (!sameSummary(prior.summary, message.summary)) throw new Error("summary_conflict");
      return "duplicate";
    }
    if (message.summary.count !== this.manifest.chunk_size) throw new Error("invalid_summary");
    Object.freeze(message.summary);
    this.results.set(index, Object.freeze(message));
    this.#leases.delete(index);
    return "accepted";
  }
}

export function inventory(replica) {
  return wireMessage("sync", {
    manifests: Object.fromEntries([...replica].map(([id, state]) => {
      const bits = new Uint8Array(Math.ceil(state.manifest.chunk_count / 8));
      for (const index of state.results.keys()) bits[index >> 3] |= 1 << (index % 8);
      const { status, revision } = state.lifecycle;
      return [id, { status, revision, completed: Array.from(bits, (byte) => byte.toString(16).padStart(2, "0")).join("") }];
    })),
  });
}

export function delta(replica, sync) {
  validate(sync);
  if (sync.type !== "sync") throw new Error("invalid_message");
  const messages = [];
  for (const [id, state] of replica) {
    const known = Object.hasOwn(sync.manifests, id) ? sync.manifests[id] : undefined;
    if (!known) messages.push(state.manifest);
    if (!known || compareLifecycle(state.lifecycle, known) > 0) messages.push(state.lifecycle);
    for (const [index, result] of state.results) {
      const offset = 2 * (index >> 3);
      const byte = Number.parseInt(known?.completed.slice(offset, offset + 2), 16);
      if (!(byte & (1 << (index % 8)))) messages.push(result);
    }
  }
  return messages;
}
