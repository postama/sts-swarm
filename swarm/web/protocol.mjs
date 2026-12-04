export const protocolVersion = 1;

const fields = {
  hello: ["peer_id", "runtime", "workers", "engine_version"],
  manifest: ["id", "workload", "start_seed", "chunk_size", "chunk_count", "engine_version"],
  claim: ["manifest_id", "chunk_index", "peer_id", "lease_ms"],
  result: ["manifest_id", "chunk_index", "peer_id", "digest", "summary"],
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
    nonnegative(m.start_seed) && positive(m.chunk_size) && positive(m.chunk_count) &&
    identifier(m.engine_version) && BigInt(m.start_seed) + BigInt(m.chunk_size) * BigInt(m.chunk_count) - 1n <=
      BigInt(Number.MAX_SAFE_INTEGER),
  claim: (m) => validChunkFields(m) && positive(m.lease_ms),
  result: (m) => validChunkFields(m) && typeof m.digest === "string" && /^[0-9a-f]{64}(?![\s\S])/.test(m.digest) &&
    hasFields(m.summary, summaryFields) && summaryFields.every((key) => nonnegative(m.summary[key])),
};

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
  results = new Map();

  constructor(manifest) {
    this.manifest = validate(manifest);
    if (manifest.type !== "manifest") throw new Error("invalid_message");
  }

  #chunk(message, type) {
    validate(message);
    if (message.type !== type) throw new Error("invalid_message");
    if (message.manifest_id !== this.manifest.id) throw new Error("wrong_manifest");
    if (message.chunk_index >= this.manifest.chunk_count) throw new Error("invalid_chunk");
    return message.chunk_index;
  }

  available(index, now) {
    return !this.results.has(index) && (this.#leases.get(index) ?? now) <= now;
  }

  claim(message, now) {
    const index = this.#chunk(message, "claim");
    if (!this.available(index, now)) return false;
    this.#leases.set(index, now + message.lease_ms);
    return true;
  }

  acceptResult(message) {
    const index = this.#chunk(message, "result");
    const prior = this.results.get(index);
    if (prior) {
      if (prior.digest !== message.digest) throw new Error("digest_conflict");
      return "duplicate";
    }
    if (message.summary.count !== this.manifest.chunk_size) throw new Error("invalid_summary");
    this.results.set(index, message);
    this.#leases.delete(index);
    return "accepted";
  }
}
