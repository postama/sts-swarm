export const maxSeriesRounds = 200;

export const protocolVersion = 3;
export const maxLeaseMs = 15_000;
const maxChunks = 1024;
const adminTypes = ["manifest", "lifecycle", "training"];
const statuses = ["active", "paused", "canceled"];

const fields = {
  hello: ["peer_id", "runtime", "workers", "engine_version"],
  manifest: ["id", "workload", "start_seed", "chunk_size", "chunk_count", "engine_version"],
  claim: ["manifest_id", "chunk_index", "peer_id", "ttl_ms"],
  result: ["manifest_id", "chunk_index", "peer_id", "digest", "summary"],
  lifecycle: ["manifest_id", "status", "revision"],
  training: ["manifest_id", "model_revision", "initial_loss", "epochs", "examples", "optimizer_steps", "completed_at"],
  blob_request: ["digest"],
  blob_part: ["digest", "index", "parts", "data"],
  presence: ["peer_id", "slot_sims_per_sec_milli"],
  sync: ["manifests"],
  sync_done: [],
};
export const campaignCharacters = ["ironclad", "silent", "defect", "watcher"];
const campaignFields = ["model_revision", "simulations", "character", "strategic_replay_rounds", "tactical_replay_rounds"];
const strategicReportFields = ["strategic_initial_loss", "strategic_epochs", "strategic_examples", "strategic_optimizer_steps", "analytics_revision"];
const learningFields = [
  "series_id", "round", "rounds", "ascension", "width", "layers", "heads", "learning_rate",
  "phase", "eval_runs", "created_at",
];
const optionalLearningFields = [
  "eval_start_seed", "eval_panel", "eval_role", "label",
  "launch_mode", "optimizer_state", "init_seed", "parent_model_revision",
];
const finalEvalRoles = ["baseline", "candidate"];
const launchProvenanceFields = ["launch_mode", "optimizer_state", "init_seed", "parent_model_revision"];
const summaryFields = [
  "count", "wins", "losses", "truncated", "hp", "decisions", "act_ii", "act_iii",
  "total_floors", "combats", "combat_wins", "combat_hp", "combat_deck_size", "card_claims", "card_skips",
];
const identifier = (value) => typeof value === "string" && /^[A-Za-z0-9_.:-]{1,128}(?![\s\S])/.test(value);
const nonnegative = (value) => Number.isSafeInteger(value) && value >= 0;
export const validRoom = (value) => typeof value === "string" && /^[A-Za-z0-9_-]{1,64}(?![\s\S])/.test(value);
const hex = (value, size) => typeof value === "string" && value.length === size * 2 && !/[^0-9a-f]/.test(value);
export const toHex = (bytes) => Array.from(new Uint8Array(bytes), (byte) => byte.toString(16).padStart(2, "0")).join("");
export const fromHex = (value) => Uint8Array.from(value.match(/../g), (byte) => Number.parseInt(byte, 16));
const positive = (value) => nonnegative(value) && value > 0;
const integerIn = (value, min, max) => Number.isInteger(value) && value >= min && value <= max;
const loss = (value) => Number.isFinite(value) && value >= 0;
const epochs = (rows, validLoss) => Array.isArray(rows) && rows.length === 3 && rows.every((row) =>
  Array.isArray(row) && row.length === 2 && validLoss(row[0]) && loss(row[1]));
export const blobPartBytes = 12 * 1024;
export const maxBlobParts = 2048;

function hasFields(value, keys) {
  return value !== null && typeof value === "object" &&
    Object.keys(value).length === keys.length && keys.every((key) => Object.hasOwn(value, key));
}

const validFields = {
  hello: (m) => identifier(m.peer_id) && identifier(m.runtime) && nonnegative(m.workers) && m.workers <= 64 &&
    identifier(m.engine_version) && (m.runtime === "control_plane" ? m.workers === 0 : positive(m.workers)),
  manifest: (m) => identifier(m.id) && ![".", ".."].includes(m.id) && identifier(m.engine_version) && validCampaign(m),
  claim: (m) => validChunkFields(m) && integerIn(m.ttl_ms, 1, maxLeaseMs),
  result: (m) => validChunkFields(m) && typeof m.digest === "string" && /^[0-9a-f]{64}(?![\s\S])/.test(m.digest) &&
    validSummary(m.summary),
  lifecycle: (m) => identifier(m.manifest_id) && validLifecycle(m) && positive(m.revision),
  training: (m) => identifier(m.manifest_id) && hex(m.model_revision, 32) &&
    positive(m.completed_at) && loss(m.initial_loss) && positive(m.examples) && positive(m.optimizer_steps) &&
    epochs(m.epochs, loss) && hex(m.analytics_revision, 32) && Number.isFinite(m.strategic_initial_loss) &&
    nonnegative(m.strategic_examples) && nonnegative(m.strategic_optimizer_steps) &&
    (m.strategic_examples === 0
      ? Array.isArray(m.strategic_epochs) && m.strategic_epochs.length === 0
      : epochs(m.strategic_epochs, Number.isFinite)),
  blob_request: (m) => hex(m.digest, 32),
  blob_part: (m) => hex(m.digest, 32) && positive(m.parts) && m.parts <= maxBlobParts &&
    nonnegative(m.index) && m.index < m.parts && typeof m.data === "string" &&
    m.data.length > 0 && m.data.length <= blobPartBytes * 4 / 3,
  presence: (m) => identifier(m.peer_id) && Array.isArray(m.slot_sims_per_sec_milli) &&
    m.slot_sims_per_sec_milli.length <= 64 && m.slot_sims_per_sec_milli.every(nonnegative),
  sync_done: () => true,
  sync: (m) => m.manifests !== null && typeof m.manifests === "object" && !Array.isArray(m.manifests) &&
    Object.entries(m.manifests).every(([id, entry]) => identifier(id) &&
      hasFields(entry, ["status", "revision", "completed", "trained"]) && validLifecycle(entry) &&
      typeof entry.trained === "boolean" &&
      typeof entry.completed === "string" && entry.completed.length <= maxChunks / 4 &&
      /^(?:[0-9a-f]{2})+(?![\s\S])/.test(entry.completed)),
};

function validSummary(summary) {
  return hasFields(summary, summaryFields) && summaryFields.every((key) => nonnegative(summary[key])) &&
    summary.count === 1 && summary.wins + summary.losses + summary.truncated === summary.count &&
    summary.act_iii <= summary.act_ii && summary.act_ii <= summary.count && summary.combat_wins <= summary.combats;
}

function validCampaign(m) {
  return m.workload === "campaign_self_play" && m.chunk_size === 1 &&
    (m.character === "all" || campaignCharacters.includes(m.character)) &&
    m.strategic_replay_rounds === 1 && m.tactical_replay_rounds === 3 &&
    hex(m.model_revision, 32) && integerIn(m.simulations, 1, 64) &&
    integerIn(m.chunk_count, 1, maxChunks) && nonnegative(m.start_seed) &&
    identifier(m.series_id) && integerIn(m.rounds, 1, maxSeriesRounds) && integerIn(m.round, 1, m.rounds) &&
    integerIn(m.ascension, 0, 13) && integerIn(m.width, 8, 128) && m.width % 2 === 0 &&
    integerIn(m.layers, 1, 4) && integerIn(m.heads, 1, 8) && m.width % m.heads === 0 &&
    Number.isFinite(m.learning_rate) && m.learning_rate >= 1e-5 && m.learning_rate <= 0.1 &&
    positive(m.created_at) && integerIn(m.eval_runs, 0, 256) &&
    (!Object.hasOwn(m, "label") || (typeof m.label === "string" && m.label === m.label.trim() && m.label.length <= 48)) &&
    validLaunchProvenance(m) &&
    validSeedPlan(m);
}

function validLaunchProvenance(m) {
  if (!launchProvenanceFields.some((key) => Object.hasOwn(m, key))) return true;
  if (m.launch_mode === "fresh") {
    return m.optimizer_state === "fresh" && Object.hasOwn(m, "init_seed") && nonnegative(m.init_seed) &&
      !Object.hasOwn(m, "parent_model_revision");
  }
  if (m.launch_mode === "resume") {
    return m.optimizer_state === "restored" && Object.hasOwn(m, "parent_model_revision") &&
      hex(m.parent_model_revision, 32) && !Object.hasOwn(m, "init_seed") &&
      (m.phase !== "train" || m.round !== 1 || m.model_revision === m.parent_model_revision);
  }
  return false;
}

export const roundId = (series, round) => `${series}:${round}`;
export const evalId = (series, round) => `${roundId(series, round)}:eval`;
export const finalEvalId = (series, role) => `${series}:final:${role}`;

function validSeedPlan(m) {
  if ((m.eval_runs > 0 || Object.hasOwn(m, "eval_start_seed")) && !nonnegative(m.eval_start_seed)) return false;
  const hasFinalPanel = Object.hasOwn(m, "eval_panel") || Object.hasOwn(m, "eval_role");
  const isFinalEval = m.eval_panel === "final";
  if (hasFinalPanel && (!isFinalEval || m.phase !== "eval" || !finalEvalRoles.includes(m.eval_role))) return false;
  const seedLimit = BigInt(Number.MAX_SAFE_INTEGER) + 1n;
  const evalStart = BigInt(m.eval_start_seed ?? 0);
  const evalEnd = evalStart + BigInt(m.eval_runs);
  if (evalEnd > seedLimit) return false;
  const roundSize = BigInt(m.chunk_count);
  if (m.phase === "eval") {
    const expectedId = isFinalEval ? finalEvalId(m.series_id, m.eval_role) : evalId(m.series_id, m.round);
    return m.id === expectedId && m.eval_runs > 0 &&
      m.start_seed === m.eval_start_seed && roundSize === BigInt(m.eval_runs);
  }
  if (m.phase !== "train" || m.id !== roundId(m.series_id, m.round) ||
      !identifier(m.eval_runs ? evalId(m.series_id, m.rounds) : roundId(m.series_id, m.rounds))) return false;
  const trainStart = BigInt(m.start_seed) - roundSize * BigInt(m.round - 1);
  const trainEnd = trainStart + roundSize * BigInt(m.rounds);
  return trainStart >= 0n && trainEnd <= seedLimit &&
    (m.eval_runs === 0 || evalEnd <= trainStart || evalStart >= trainEnd);
}

function validLifecycle(message) {
  if (!statuses.includes(message.status) || !nonnegative(message.revision)) return false;
  if (!Object.hasOwn(message, "reissue_chunks")) return true;
  if (message.status !== "active") return false;
  const chunks = message.reissue_chunks;
  return Array.isArray(chunks) && chunks.length > 0 && chunks.length <= maxChunks &&
    chunks.every((idx, i) => nonnegative(idx) && idx < maxChunks && (i === 0 || idx > chunks[i - 1]));
}

export function sameManifest(left, right) {
  return [...fields.manifest, ...learningFields, ...optionalLearningFields, ...campaignFields, "room", "type", "protocol_version"]
    .every((key) => left[key] === right[key]);
}

export function sameSummary(left, right) {
  return summaryFields.every((key) => left[key] === right[key]);
}

function validChunkFields(m) {
  return identifier(m.manifest_id) && nonnegative(m.chunk_index) && identifier(m.peer_id);
}

export function validate(message) {
  if (message && Object.hasOwn(message, "protocol_version") &&
      message.protocol_version !== protocolVersion) {
    throw new Error("version_mismatch");
  }
  const type = message?.type;
  const admin = adminTypes.includes(type);
  const authFields = admin ? ["room", "signature"] : [];
  let extra = [];
  if (type === "manifest") {
    extra = [...learningFields, ...campaignFields,
      ...optionalLearningFields.filter((key) => Object.hasOwn(message, key))];
  }
  if (type === "training") extra = strategicReportFields;
  if (type === "lifecycle" && Object.hasOwn(message, "reissue_chunks")) extra = ["reissue_chunks"];
  if (!message || message.protocol_version !== protocolVersion || typeof type !== "string" || !Object.hasOwn(fields, type) ||
      !hasFields(message, ["type", "protocol_version", ...fields[type], ...extra, ...authFields]) || !validFields[type](message) ||
      (admin && (!validRoom(message.room) || !hex(message.signature, 64)))) {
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

function canonical({ signature: _signature, ...message }) {
  const ordered = Object.fromEntries(Object.keys(message).sort().map((key) => [key, message[key]]));
  return new TextEncoder().encode(JSON.stringify(ordered));
}

export async function pinAuthority(room, publicHex) {
  if (!validRoom(room)) throw new Error("Invalid room name");
  if (!hex(publicHex, 32)) throw new Error("Enter the room's Ed25519 public key (64 lowercase hex digits)");
  const key = await crypto.subtle.importKey("raw", fromHex(publicHex), "Ed25519", false, ["verify"]);
  return Object.freeze({ room, key, publicHex });
}

export async function signAdmin(type, body, room, privateKey) {
  if (!adminTypes.includes(type)) throw new Error("invalid_admin_message");
  const timestamp = type === "training" ? { completed_at: Date.now() } :
    type === "manifest" ? { created_at: Date.now() } : {};
  const message = wireMessage(type, { ...body, ...timestamp, room, signature: "0".repeat(128) });
  const signature = await crypto.subtle.sign("Ed25519", privateKey, canonical(message));
  return { ...message, signature: toHex(signature) };
}

export async function verifyAdmin(message, authority) {
  validate(message);
  if (!adminTypes.includes(message.type) || message.room !== authority.room ||
      !await crypto.subtle.verify("Ed25519", authority.key, fromHex(message.signature), canonical(message))) {
    throw new Error("invalid_admin_signature");
  }
}

const verified = Symbol("verified manifest");

export class ManifestState {
  #leases = new Map();
  #lifecycle = Object.freeze({ status: "active", revision: 0 });
  #authority;
  #training;
  results = new Map();

  static async create(manifest, authority) {
    if (manifest.type !== "manifest") throw new Error("invalid_message");
    const immutable = Object.freeze({ ...manifest });
    await verifyAdmin(immutable, authority);
    return new ManifestState(immutable, authority, verified);
  }

  constructor(manifest, authority, proof) {
    if (proof !== verified) throw new Error("Expected a verified manifest");
    this.manifest = manifest;
    this.#authority = authority;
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

  get training() {
    return this.#training;
  }

  async acceptTraining(message) {
    await verifyAdmin(message, this.#authority);
    if (message.type !== "training" || message.manifest_id !== this.manifest.id || this.manifest.phase !== "train") {
      throw new Error("Unexpected training report");
    }
    if (this.#training) {
      if (this.#training.signature !== message.signature) throw new Error("Conflicting training report");
      return false;
    }
    this.#training = Object.freeze({
      ...message, epochs: Object.freeze(message.epochs.map(Object.freeze)),
      strategic_epochs: Object.freeze(message.strategic_epochs.map(Object.freeze)),
    });
    return true;
  }

  async updateLifecycle(message) {
    const immutable = Object.freeze({ ...message });
    if (immutable.type !== "lifecycle") throw new Error("invalid_message");
    await verifyAdmin(immutable, this.#authority);
    if (immutable.manifest_id !== this.manifest.id) throw new Error("wrong_manifest");
    if (immutable.revision <= this.#lifecycle.revision) return false;
    this.#lifecycle = immutable;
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
    const expires_at = now + message.ttl_ms;
    if (this.#lifecycle.status !== "active" || this.results.has(index) ||
        expires_at <= (this.#leases.get(index)?.expires_at ?? -Infinity)) return false;
    this.#leases.set(index, Object.freeze({ ...message, expires_at }));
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
      return [id, { status, revision, trained: Boolean(state.training), completed: toHex(bits) }];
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
    if (state.lifecycle.revision > (known?.revision ?? 0)) messages.push(state.lifecycle);
    for (const [index, result] of state.results) {
      const offset = 2 * (index >> 3);
      const byte = Number.parseInt(known?.completed.slice(offset, offset + 2), 16);
      if (!(byte & (1 << (index % 8)))) messages.push(result);
    }
    if (state.training && !known?.trained) messages.push(state.training);
  }
  return messages;
}
