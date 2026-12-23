import { execFileSync } from "node:child_process";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { constants as fsConstants } from "node:fs";
import { chmod, link, lstat, mkdir, open, readdir, readFile, rename, stat, unlink } from "node:fs/promises";
import { homedir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { canonicalPath, SpireError } from "./config.mjs";
import { isPidAlive } from "./lock.mjs";

export const RESEARCH_RECORD_VERSION = 1;
export const RESEARCH_EVIDENCE_VERSION = 1;
export const MAX_ARCHIVE_FILE_BYTES = 16 * 1024 * 1024;
export const MAX_LIST_INVESTIGATIONS = 200;

export const VALID_INVESTIGATION_STATUSES = Object.freeze([
  "planned",
  "active",
  "completed",
  "archived",
]);

export const VALID_EVIDENCE_KINDS = Object.freeze([
  "compare",
  "behavior",
  "replay",
  "analyze",
]);

const ID_RE = /^[a-z0-9][a-z0-9._-]{0,95}$/;
const HEX64_RE = /^[0-9a-f]{64}$/;
const RECORD_LOCK_MARKER = "spire-research-lock";

const FORBIDDEN_SECRET_KEYS = new Set([
  "privateKey",
  "private_key",
  "invite",
  "inviteToken",
  "invite_token",
  "inviteFile",
  "invite_file",
  "controllerState",
  "controller_state",
  "controllerOutbox",
  "controller_outbox",
  "secret",
]);

export function resolveArchiveDir(cliArchiveDir) {
  const raw = cliArchiveDir
    ?? process.env.SPIRE_ARCHIVE_DIR
    ?? (process.env.XDG_DATA_HOME
      ? join(process.env.XDG_DATA_HOME, "spire-swarm", "research")
      : join(homedir(), ".local", "share", "spire-swarm", "research"));
  if (typeof raw !== "string" || !raw.trim()) {
    throw new SpireError("INVALID_CONFIG", "Archive directory path must be a non-empty string.");
  }
  return canonicalPath(raw.trim());
}

export function validateInvestigationId(raw) {
  if (typeof raw !== "string" || !ID_RE.test(raw.trim()) || raw.includes("..")) {
    throw new SpireError(
      "BAD_ARGS",
      "Investigation ID must be 1-96 lowercase characters (a-z, 0-9, '.', '_', '-') without '..'.",
    );
  }
  return raw.trim();
}

export function validateEvidenceId(raw) {
  if (typeof raw !== "string" || !ID_RE.test(raw.trim()) || raw.includes("..")) {
    throw new SpireError(
      "BAD_ARGS",
      "Evidence ID must be 1-96 lowercase characters (a-z, 0-9, '.', '_', '-') without '..'.",
    );
  }
  return raw.trim();
}

export function generateInvestigationId(nowMs = Date.now()) {
  const d = new Date(nowMs);
  const pad = (n, w = 2) => String(n).padStart(w, "0");
  const stamp = `${d.getUTCFullYear()}${pad(d.getUTCMonth() + 1)}${pad(d.getUTCDate())}-${pad(d.getUTCHours())}${pad(d.getUTCMinutes())}${pad(d.getUTCSeconds())}`;
  const suffix = randomBytes(4).toString("hex");
  return `inv-${stamp}-${suffix}`;
}

export function generateEvidenceId(kind, nowMs = Date.now()) {
  const safeKind = VALID_EVIDENCE_KINDS.includes(kind) ? kind : "item";
  const suffix = randomBytes(4).toString("hex");
  return `ev-${safeKind}-${nowMs}-${suffix}`;
}

export function investigationPaths(archiveDir, id) {
  const safeId = validateInvestigationId(id);
  const root = canonicalPath(archiveDir);
  const investigationsDir = join(root, "investigations");
  const dir = join(investigationsDir, safeId);
  const evidenceDir = join(dir, "evidence");
  return {
    archiveDir: root,
    investigationsDir,
    dir,
    recordPath: join(dir, "record.json"),
    lockPath: join(dir, ".record.lock"),
    evidenceDir,
    evidencePath: (evidenceId) => join(evidenceDir, `${validateEvidenceId(evidenceId)}.json`),
  };
}

export function sha256Hex(content) {
  return createHash("sha256").update(content).digest("hex");
}

export function assertNoForbiddenSecrets(value, path = "$") {
  if (value === null || value === undefined || typeof value !== "object") return;
  if (Array.isArray(value)) {
    for (let i = 0; i < value.length; i += 1) {
      assertNoForbiddenSecrets(value[i], `${path}[${i}]`);
    }
    return;
  }
  for (const [key, val] of Object.entries(value)) {
    if (FORBIDDEN_SECRET_KEYS.has(key)) {
      throw new SpireError(
        "FORBIDDEN_ARCHIVE_FIELD",
        `Refusing to archive credential or controller state field '${path}.${key}'.`,
      );
    }
    assertNoForbiddenSecrets(val, `${path}.${key}`);
  }
}

export function detectCliCheckoutRevision(cwd = process.cwd()) {
  try {
    const commit = execFileSync("git", ["rev-parse", "HEAD"], {
      cwd,
      encoding: "utf8",
      stdio: ["ignore", "pipe", "ignore"],
      timeout: 2_000,
    }).trim();
    if (!/^[0-9a-f]{7,64}$/i.test(commit)) {
      return {
        commit: null,
        dirty: null,
        source: "missing",
        label: "CLI checkout revision unavailable",
      };
    }
    let dirty = null;
    try {
      const statusOut = execFileSync("git", ["status", "--porcelain"], {
        cwd,
        encoding: "utf8",
        stdio: ["ignore", "pipe", "ignore"],
        timeout: 2_000,
      }).trim();
      dirty = statusOut.length > 0;
    } catch {
      dirty = null;
    }
    return {
      commit,
      dirty,
      source: "cli_checkout",
      label: "Taken from local CLI git checkout (not independently verified against remote workers)",
    };
  } catch {
    return {
      commit: null,
      dirty: null,
      source: "missing",
      label: "CLI checkout revision unavailable",
    };
  }
}

async function readBoundedFileText(filePath, { maxBytes = MAX_ARCHIVE_FILE_BYTES, missingCode = "ARCHIVE_NOT_FOUND" } = {}) {
  let info;
  try {
    info = await lstat(filePath);
  } catch (error) {
    if (error.code === "ENOENT") {
      throw new SpireError(missingCode, `Archive file not found: ${filePath}`);
    }
    throw new SpireError("ARCHIVE_IO_ERROR", `Cannot stat archive file (${error.code ?? error.message}).`);
  }
  if (info.isSymbolicLink() || !info.isFile()) {
    throw new SpireError("ARCHIVE_CORRUPT", "Archive entry must be a regular non-symlink file.");
  }
  if (info.size > maxBytes) {
    throw new SpireError("ARCHIVE_TOO_LARGE", `Archive file exceeds maximum allowed size (${maxBytes} bytes).`);
  }
  let text;
  try {
    text = await readFile(filePath, "utf8");
  } catch (error) {
    throw new SpireError("ARCHIVE_IO_ERROR", `Cannot read archive file (${error.code ?? error.message}).`);
  }
  if (Buffer.byteLength(text, "utf8") > maxBytes) {
    throw new SpireError("ARCHIVE_TOO_LARGE", `Archive file exceeds maximum allowed size (${maxBytes} bytes).`);
  }
  return text;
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
    throw new SpireError("ARCHIVE_IO_ERROR", `Failed to write archive file (${error.code ?? error.message}).`);
  }
  return { encoded, sha256: sha256Hex(encoded) };
}

/**
 * Write an immutable evidence JSON file atomically without ever overwriting an existing file.
 * Uses fsynced temp file + hard link (fails with EEXIST if target already exists) + unlink temp.
 */
async function writeImmutableJson(filePath, data) {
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
    await link(tempPath, filePath);
    await unlink(tempPath).catch(() => {});
  } catch (error) {
    if (handle) await handle.close().catch(() => {});
    await unlink(tempPath).catch(() => {});
    if (error.code === "EEXIST") {
      throw new SpireError("EVIDENCE_EXISTS", `Immutable evidence file already exists: ${filePath}`);
    }
    throw new SpireError("ARCHIVE_IO_ERROR", `Failed to write immutable evidence file (${error.code ?? error.message}).`);
  }
  return { encoded, sha256: sha256Hex(encoded) };
}

async function safeUnlinkIfSameInode(lockPath, expectedIno) {
  try {
    const info = await stat(lockPath);
    if (info.ino !== expectedIno) return false;
    await unlink(lockPath);
    return true;
  } catch (error) {
    if (error.code === "ENOENT") return true;
    return false;
  }
}

export async function withRecordLock(lockPath, fn, { timeoutMs = 5_000 } = {}) {
  const instanceId = randomUUID();
  const payload = JSON.stringify({
    marker: RECORD_LOCK_MARKER,
    version: 1,
    pid: process.pid,
    instanceId,
    createdAt: Date.now(),
  });
  await mkdir(dirname(lockPath), { recursive: true, mode: 0o700 });

  const deadline = Date.now() + timeoutMs;
  let acquired = false;
  while (Date.now() <= deadline) {
    try {
      const handle = await open(
        lockPath,
        fsConstants.O_CREAT | fsConstants.O_EXCL | fsConstants.O_WRONLY,
        0o600,
      );
      try {
        await handle.writeFile(payload, "utf8");
      } finally {
        await handle.close();
      }
      acquired = true;
      break;
    } catch (error) {
      if (error.code !== "EEXIST") {
        throw new SpireError("ARCHIVE_IO_ERROR", `Failed to acquire archive lock (${error.code ?? error.message}).`);
      }
    }

    let info;
    try {
      info = await stat(lockPath);
    } catch (error) {
      if (error.code === "ENOENT") continue;
      throw new SpireError("ARCHIVE_IO_ERROR", `Failed to inspect archive lock (${error.code ?? error.message}).`);
    }

    let existing = null;
    try {
      const raw = await readFile(lockPath, "utf8");
      if (raw.trim()) existing = JSON.parse(raw);
    } catch {
      existing = null;
    }

    if (!existing || existing.marker !== RECORD_LOCK_MARKER) {
      // Newly created or corrupted lock: wait briefly before reclaiming if stale.
      if (Date.now() - info.mtimeMs > 1_000) {
        await safeUnlinkIfSameInode(lockPath, info.ino);
        continue;
      }
      await delay(25);
      continue;
    }

    if (!isPidAlive(existing.pid)) {
      await safeUnlinkIfSameInode(lockPath, info.ino);
      continue;
    }

    await delay(25);
  }

  if (!acquired) {
    throw new SpireError("ARCHIVE_LOCK_TIMEOUT", "Timed out waiting for exclusive investigation record lock.");
  }

  try {
    return await fn();
  } finally {
    try {
      const raw = await readFile(lockPath, "utf8");
      const current = JSON.parse(raw);
      if (current?.instanceId === instanceId) {
        await unlink(lockPath).catch(() => {});
      }
    } catch {
      // Lock already removed or unreadable.
    }
  }
}

function normalizeNullableString(value, fieldName, { maxLen = 4096 } = {}) {
  if (value === undefined || value === null) return null;
  if (typeof value !== "string") {
    throw new SpireError("BAD_ARGS", `${fieldName} must be a string or null.`);
  }
  const trimmed = value.trim();
  if (trimmed.length > maxLen) {
    throw new SpireError("BAD_ARGS", `${fieldName} exceeds maximum length of ${maxLen} characters.`);
  }
  return trimmed.length > 0 ? trimmed : null;
}

function normalizeScope(rawScope, fieldName = "expectedScope") {
  if (rawScope === undefined || rawScope === null) return null;
  if (typeof rawScope !== "object" || Array.isArray(rawScope)) {
    throw new SpireError("BAD_ARGS", `${fieldName} must be an object or null.`);
  }
  const allowed = ["origin", "room", "admin", "engineVersion"];
  const unknown = Object.keys(rawScope).filter((k) => !allowed.includes(k));
  if (unknown.length) {
    throw new SpireError("BAD_ARGS", `${fieldName} contains unsupported fields: ${unknown.sort().join(", ")}.`);
  }
  const scope = {};
  if (rawScope.origin !== undefined && rawScope.origin !== null) {
    scope.origin = normalizeNullableString(rawScope.origin, `${fieldName}.origin`, { maxLen: 256 });
  }
  if (rawScope.room !== undefined && rawScope.room !== null) {
    scope.room = normalizeNullableString(rawScope.room, `${fieldName}.room`, { maxLen: 64 });
  }
  if (rawScope.admin !== undefined && rawScope.admin !== null) {
    const admin = normalizeNullableString(rawScope.admin, `${fieldName}.admin`, { maxLen: 64 });
    if (admin && !HEX64_RE.test(admin)) {
      throw new SpireError("BAD_ARGS", `${fieldName}.admin must be 64 lowercase hex characters.`);
    }
    scope.admin = admin;
  }
  if (rawScope.engineVersion !== undefined && rawScope.engineVersion !== null) {
    const engineVersion = normalizeNullableString(rawScope.engineVersion, `${fieldName}.engineVersion`, { maxLen: 64 });
    if (engineVersion && !HEX64_RE.test(engineVersion)) {
      throw new SpireError("BAD_ARGS", `${fieldName}.engineVersion must be 64 lowercase hex characters.`);
    }
    scope.engineVersion = engineVersion;
  }
  return Object.keys(scope).length > 0 ? scope : null;
}

export function findScopeMismatches(observedScope, expectedScope) {
  if (!expectedScope) return [];
  const fields = ["origin", "room", "admin", "engineVersion"];
  const mismatches = [];
  for (const field of fields) {
    if (expectedScope[field] !== undefined && expectedScope[field] !== null) {
      if (observedScope?.[field] !== expectedScope[field]) {
        mismatches.push({
          field,
          expected: expectedScope[field],
          observed: observedScope?.[field] ?? null,
        });
      }
    }
  }
  return mismatches;
}

function normalizeLinkedSeries(rawList) {
  if (rawList === undefined || rawList === null) return [];
  if (!Array.isArray(rawList)) {
    throw new SpireError("BAD_ARGS", "linkedSeries must be an array.");
  }
  const byId = new Map();
  for (const item of rawList) {
    if (typeof item === "string") {
      const seriesId = item.trim();
      if (!seriesId) continue;
      if (!byId.has(seriesId)) {
        byId.set(seriesId, { seriesId, rounds: [], modelRevisions: [], label: null });
      }
      continue;
    }
    if (!item || typeof item !== "object" || Array.isArray(item)) {
      throw new SpireError("BAD_ARGS", "Each linkedSeries entry must be a string or object.");
    }
    const seriesId = normalizeNullableString(item.seriesId, "linkedSeries[].seriesId", { maxLen: 128 });
    if (!seriesId) {
      throw new SpireError("BAD_ARGS", "linkedSeries[].seriesId must be a non-empty string.");
    }
    const existing = byId.get(seriesId) ?? { seriesId, rounds: [], modelRevisions: [], label: null };
    if (Array.isArray(item.rounds)) {
      for (const r of item.rounds) {
        if (!Number.isInteger(r) || r < 1) {
          throw new SpireError("BAD_ARGS", "linkedSeries[].rounds entries must be positive integers.");
        }
        if (!existing.rounds.includes(r)) existing.rounds.push(r);
      }
    }
    if (Array.isArray(item.modelRevisions)) {
      for (const rev of item.modelRevisions) {
        if (typeof rev !== "string" || !HEX64_RE.test(rev.trim())) {
          throw new SpireError("BAD_ARGS", "linkedSeries[].modelRevisions entries must be 64 lowercase hex characters.");
        }
        const clean = rev.trim();
        if (!existing.modelRevisions.includes(clean)) existing.modelRevisions.push(clean);
      }
    }
    if (item.label !== undefined && item.label !== null) {
      existing.label = normalizeNullableString(item.label, "linkedSeries[].label", { maxLen: 256 });
    }
    existing.rounds.sort((a, b) => a - b);
    existing.modelRevisions.sort();
    byId.set(seriesId, existing);
  }
  return [...byId.values()].sort((a, b) => a.seriesId.localeCompare(b.seriesId));
}

export function mergeLinkedSeries(existing, additions) {
  return normalizeLinkedSeries([...(existing ?? []), ...(additions ?? [])]);
}

export function computeRecordProvenance(record) {
  const seriesIds = new Set();
  const modelRevisions = new Set();
  const engineVersions = new Set();

  for (const link of record.linkedSeries ?? []) {
    if (link.seriesId) seriesIds.add(link.seriesId);
    for (const rev of link.modelRevisions ?? []) {
      if (HEX64_RE.test(rev)) modelRevisions.add(rev);
    }
  }
  if (record.revisions?.engine?.engineVersion && HEX64_RE.test(record.revisions.engine.engineVersion)) {
    engineVersions.add(record.revisions.engine.engineVersion);
  }
  for (const ev of record.evidence ?? []) {
    if (ev.scope?.engineVersion && HEX64_RE.test(ev.scope.engineVersion)) {
      engineVersions.add(ev.scope.engineVersion);
    }
    if (ev.summary?.seriesId) seriesIds.add(ev.summary.seriesId);
    for (const rev of ev.summary?.modelRevisions ?? []) {
      if (typeof rev === "string" && HEX64_RE.test(rev)) modelRevisions.add(rev);
    }
  }

  const missing = [];
  if (!record.hypothesis) missing.push("hypothesis");
  if (!record.controls) missing.push("controls");
  if (!record.primaryMetric) missing.push("primaryMetric");
  if (!record.workloadBudget) missing.push("workloadBudget");
  if (!record.revisions?.code?.commit) missing.push("codeRevision");
  if (engineVersions.size === 0) missing.push("engineVersion");
  if (seriesIds.size === 0) missing.push("linkedSeries");
  if (modelRevisions.size === 0) missing.push("modelRevisions");

  return {
    resolvedSeriesIds: [...seriesIds].sort(),
    resolvedModelRevisions: [...modelRevisions].sort(),
    resolvedEngineVersions: [...engineVersions].sort(),
    missing,
  };
}

export function validateRecordObject(parsed, expectedId = null) {
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    throw new SpireError("ARCHIVE_CORRUPT", "Investigation record must be a JSON object.");
  }
  if (parsed.version !== RESEARCH_RECORD_VERSION) {
    throw new SpireError(
      "ARCHIVE_CORRUPT",
      `Unsupported investigation record version: ${String(parsed.version)}.`,
    );
  }
  if (typeof parsed.id !== "string" || !ID_RE.test(parsed.id)) {
    throw new SpireError("ARCHIVE_CORRUPT", "Investigation record has an invalid id.");
  }
  if (expectedId && parsed.id !== expectedId) {
    throw new SpireError("ARCHIVE_CORRUPT", `Investigation record id '${parsed.id}' does not match directory '${expectedId}'.`);
  }
  if (!Number.isSafeInteger(parsed.createdAt) || !Number.isSafeInteger(parsed.updatedAt)) {
    throw new SpireError("ARCHIVE_CORRUPT", "Investigation record is missing valid timestamps.");
  }
  if (!VALID_INVESTIGATION_STATUSES.includes(parsed.status)) {
    throw new SpireError("ARCHIVE_CORRUPT", `Investigation record has invalid status '${String(parsed.status)}'.`);
  }
  if (!Array.isArray(parsed.evidence)) {
    throw new SpireError("ARCHIVE_CORRUPT", "Investigation record evidence field must be an array.");
  }
  for (const ev of parsed.evidence) {
    if (!ev || typeof ev !== "object" || typeof ev.evidenceId !== "string" || !ID_RE.test(ev.evidenceId)) {
      throw new SpireError("ARCHIVE_CORRUPT", "Investigation record contains an invalid evidence reference.");
    }
    if (!VALID_EVIDENCE_KINDS.includes(ev.kind)) {
      throw new SpireError("ARCHIVE_CORRUPT", `Evidence reference '${ev.evidenceId}' has invalid kind '${String(ev.kind)}'.`);
    }
    if (typeof ev.sha256 !== "string" || !HEX64_RE.test(ev.sha256)) {
      throw new SpireError("ARCHIVE_CORRUPT", `Evidence reference '${ev.evidenceId}' has invalid sha256.`);
    }
    if (typeof ev.file !== "string" || ev.file !== `evidence/${ev.evidenceId}.json`) {
      throw new SpireError("ARCHIVE_CORRUPT", `Evidence reference '${ev.evidenceId}' has invalid file path.`);
    }
  }
  return parsed;
}

export async function createInvestigation(archiveDir, input = {}, { now = () => Date.now(), cwd = process.cwd() } = {}) {
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    throw new SpireError("BAD_ARGS", "Investigation input must be a JSON object.");
  }
  assertNoForbiddenSecrets(input);

  const nowMs = now();
  const id = input.id !== undefined && input.id !== null
    ? validateInvestigationId(input.id)
    : generateInvestigationId(nowMs);
  const paths = investigationPaths(archiveDir, id);

  const status = input.status === undefined || input.status === null ? "planned" : String(input.status).trim();
  if (!VALID_INVESTIGATION_STATUSES.includes(status)) {
    throw new SpireError("BAD_ARGS", `status must be one of: ${VALID_INVESTIGATION_STATUSES.join(", ")}.`);
  }

  let codeRevision;
  if (input.codeRevision !== undefined && input.codeRevision !== null) {
    const commit = normalizeNullableString(input.codeRevision, "codeRevision", { maxLen: 64 });
    codeRevision = commit
      ? { commit, dirty: null, source: "explicit", label: "Explicitly provided code revision" }
      : detectCliCheckoutRevision(cwd);
  } else {
    codeRevision = detectCliCheckoutRevision(cwd);
  }

  const explicitEngine = normalizeNullableString(input.engineVersion, "engineVersion", { maxLen: 64 });
  if (explicitEngine && !HEX64_RE.test(explicitEngine)) {
    throw new SpireError("BAD_ARGS", "engineVersion must be 64 lowercase hex characters.");
  }
  const expectedScope = normalizeScope(input.expectedScope, "expectedScope");
  const engineVersion = explicitEngine ?? expectedScope?.engineVersion ?? null;

  const initialObservations = [];
  if (Array.isArray(input.observations)) {
    for (const obs of input.observations) {
      const text = typeof obs === "string"
        ? normalizeNullableString(obs, "observations[]")
        : normalizeNullableString(obs?.text, "observations[].text");
      if (!text) continue;
      initialObservations.push({
        id: `obs-${nowMs}-${randomBytes(3).toString("hex")}`,
        recordedAt: Number.isSafeInteger(obs?.recordedAt) ? obs.recordedAt : nowMs,
        text,
        evidenceIds: Array.isArray(obs?.evidenceIds)
          ? obs.evidenceIds.map((eid) => validateEvidenceId(eid))
          : [],
      });
    }
  } else if (typeof input.observation === "string" && input.observation.trim()) {
    initialObservations.push({
      id: `obs-${nowMs}-${randomBytes(3).toString("hex")}`,
      recordedAt: nowMs,
      text: input.observation.trim(),
      evidenceIds: [],
    });
  }

  const record = {
    version: RESEARCH_RECORD_VERSION,
    id,
    createdAt: nowMs,
    updatedAt: nowMs,
    status,
    title: normalizeNullableString(input.title, "title", { maxLen: 256 }),
    hypothesis: normalizeNullableString(input.hypothesis, "hypothesis"),
    controls: normalizeNullableString(input.controls, "controls"),
    primaryMetric: normalizeNullableString(input.primaryMetric, "primaryMetric", { maxLen: 512 }),
    workloadBudget: input.workloadBudget ?? null,
    linkedSeries: normalizeLinkedSeries(input.linkedSeries),
    configuration: input.configuration ?? null,
    revisions: {
      code: codeRevision,
      engine: {
        engineVersion,
        source: engineVersion ? "explicit" : "missing",
      },
    },
    expectedScope,
    provenance: null,
    observations: initialObservations,
    conclusion: normalizeNullableString(input.conclusion, "conclusion"),
    nextQuestion: normalizeNullableString(input.nextQuestion, "nextQuestion"),
    evidence: [],
  };
  record.provenance = computeRecordProvenance(record);

  await mkdir(paths.evidenceDir, { recursive: true, mode: 0o700 });
  return await withRecordLock(paths.lockPath, async () => {
    try {
      await lstat(paths.recordPath);
      throw new SpireError("INVESTIGATION_EXISTS", `Investigation '${id}' already exists.`);
    } catch (error) {
      if (error instanceof SpireError) throw error;
      if (error.code !== "ENOENT") {
        throw new SpireError("ARCHIVE_IO_ERROR", `Cannot check investigation path (${error.code ?? error.message}).`);
      }
    }
    await atomicWriteJson(paths.recordPath, record);
    return { record, paths };
  });
}

export async function readInvestigation(archiveDir, id, { verifyEvidenceFiles = true } = {}) {
  const paths = investigationPaths(archiveDir, id);
  const raw = await readBoundedFileText(paths.recordPath, { missingCode: "INVESTIGATION_NOT_FOUND" });
  let parsed;
  try {
    parsed = JSON.parse(raw);
  } catch {
    throw new SpireError("ARCHIVE_CORRUPT", `Investigation '${id}' record.json is not valid JSON.`);
  }
  const record = validateRecordObject(parsed, paths.recordPath ? validateInvestigationId(id) : null);

  if (verifyEvidenceFiles) {
    const missingEvidence = [];
    for (const ref of record.evidence) {
      const evPath = paths.evidencePath(ref.evidenceId);
      try {
        const info = await lstat(evPath);
        if (info.isSymbolicLink() || !info.isFile()) {
          missingEvidence.push(ref.evidenceId);
        }
      } catch {
        missingEvidence.push(ref.evidenceId);
      }
    }
    if (missingEvidence.length > 0) {
      throw new SpireError(
        "ARCHIVE_INCOMPLETE",
        `Investigation '${record.id}' references missing or invalid evidence file(s): ${missingEvidence.join(", ")}.`,
        { investigationId: record.id, missingEvidence },
      );
    }
  }

  return { record, paths };
}

export async function updateInvestigation(archiveDir, id, patch = {}, { now = () => Date.now() } = {}) {
  if (!patch || typeof patch !== "object" || Array.isArray(patch)) {
    throw new SpireError("BAD_ARGS", "Update payload must be a JSON object.");
  }
  assertNoForbiddenSecrets(patch);
  const paths = investigationPaths(archiveDir, id);

  return await withRecordLock(paths.lockPath, async () => {
    const { record } = await readInvestigation(archiveDir, id, { verifyEvidenceFiles: true });
    const nowMs = now();

    if (patch.status !== undefined) {
      const status = String(patch.status).trim();
      if (!VALID_INVESTIGATION_STATUSES.includes(status)) {
        throw new SpireError("BAD_ARGS", `status must be one of: ${VALID_INVESTIGATION_STATUSES.join(", ")}.`);
      }
      record.status = status;
    }
    if (patch.title !== undefined) record.title = normalizeNullableString(patch.title, "title", { maxLen: 256 });
    if (patch.hypothesis !== undefined) record.hypothesis = normalizeNullableString(patch.hypothesis, "hypothesis");
    if (patch.controls !== undefined) record.controls = normalizeNullableString(patch.controls, "controls");
    if (patch.primaryMetric !== undefined) {
      record.primaryMetric = normalizeNullableString(patch.primaryMetric, "primaryMetric", { maxLen: 512 });
    }
    if (patch.workloadBudget !== undefined) record.workloadBudget = patch.workloadBudget;
    if (patch.configuration !== undefined) record.configuration = patch.configuration;
    if (patch.conclusion !== undefined) record.conclusion = normalizeNullableString(patch.conclusion, "conclusion");
    if (patch.nextQuestion !== undefined) record.nextQuestion = normalizeNullableString(patch.nextQuestion, "nextQuestion");
    if (patch.expectedScope !== undefined) {
      const nextExpectedScope = normalizeScope(patch.expectedScope, "expectedScope");
      if (nextExpectedScope && record.evidence.length > 0) {
        const conflicts = [];
        for (const ref of record.evidence) {
          const mismatches = findScopeMismatches(ref.scope, nextExpectedScope);
          if (mismatches.length > 0) {
            conflicts.push({
              evidenceId: ref.evidenceId,
              kind: ref.kind,
              mismatches,
            });
          }
        }
        if (conflicts.length > 0) {
          throw new SpireError(
            "SCOPE_MISMATCH",
            `Cannot update expectedScope for '${record.id}': conflicts with ${conflicts.length} already-attached evidence record(s) (${conflicts.map((c) => c.evidenceId).join(", ")}).`,
            { investigationId: record.id, expectedScope: nextExpectedScope, conflicts },
          );
        }
      }
      record.expectedScope = nextExpectedScope;
    }
    if (patch.engineVersion !== undefined) {
      const engineVersion = normalizeNullableString(patch.engineVersion, "engineVersion", { maxLen: 64 });
      if (engineVersion && !HEX64_RE.test(engineVersion)) {
        throw new SpireError("BAD_ARGS", "engineVersion must be 64 lowercase hex characters.");
      }
      record.revisions.engine = {
        engineVersion,
        source: engineVersion ? "explicit" : "missing",
      };
    }
    if (patch.codeRevision !== undefined) {
      const commit = normalizeNullableString(patch.codeRevision, "codeRevision", { maxLen: 64 });
      record.revisions.code = commit
        ? { commit, dirty: null, source: "explicit", label: "Explicitly provided code revision" }
        : { commit: null, dirty: null, source: "missing", label: "Cleared" };
    }
    if (patch.linkedSeries !== undefined) {
      record.linkedSeries = mergeLinkedSeries(record.linkedSeries, patch.linkedSeries);
    }
    if (typeof patch.observation === "string" && patch.observation.trim()) {
      const evidenceIds = Array.isArray(patch.observationEvidenceIds)
        ? patch.observationEvidenceIds.map((eid) => validateEvidenceId(eid))
        : [];
      record.observations.push({
        id: `obs-${nowMs}-${randomBytes(3).toString("hex")}`,
        recordedAt: nowMs,
        text: patch.observation.trim(),
        evidenceIds,
      });
    }
    if (Array.isArray(patch.observations)) {
      for (const obs of patch.observations) {
        const text = typeof obs === "string"
          ? normalizeNullableString(obs, "observations[]")
          : normalizeNullableString(obs?.text, "observations[].text");
        if (!text) continue;
        record.observations.push({
          id: `obs-${nowMs}-${randomBytes(3).toString("hex")}`,
          recordedAt: Number.isSafeInteger(obs?.recordedAt) ? obs.recordedAt : nowMs,
          text,
          evidenceIds: Array.isArray(obs?.evidenceIds)
            ? obs.evidenceIds.map((eid) => validateEvidenceId(eid))
            : [],
        });
      }
    }

    record.updatedAt = nowMs;
    record.provenance = computeRecordProvenance(record);
    await atomicWriteJson(paths.recordPath, record);
    return { record, paths };
  });
}

export async function attachImmutableEvidence(
  archiveDir,
  id,
  {
    evidenceId = null,
    kind,
    label = null,
    capturedAt = Date.now(),
    observedAt = null,
    scope,
    expectedScope = null,
    selection = {},
    preservation,
    summary = {},
    payload,
    linkedSeriesAdditions = [],
  },
) {
  if (!VALID_EVIDENCE_KINDS.includes(kind)) {
    throw new SpireError("BAD_ARGS", `Unsupported evidence kind: ${String(kind)}.`);
  }
  assertNoForbiddenSecrets(payload);
  assertNoForbiddenSecrets(summary);
  assertNoForbiddenSecrets(selection);

  const normalizedExpectedScope = expectedScope !== undefined && expectedScope !== null
    ? normalizeScope(expectedScope, "expectedScope")
    : null;
  const safeEvidenceId = evidenceId ? validateEvidenceId(evidenceId) : generateEvidenceId(kind, capturedAt);
  const paths = investigationPaths(archiveDir, id);

  // Confirm the investigation exists before acquiring the lock so missing IDs never create directories.
  await readInvestigation(archiveDir, id, { verifyEvidenceFiles: false });

  const evidenceDocument = {
    version: RESEARCH_EVIDENCE_VERSION,
    evidenceId: safeEvidenceId,
    investigationId: validateInvestigationId(id),
    kind,
    label: normalizeNullableString(label, "label", { maxLen: 256 }),
    capturedAt,
    observedAt: Number.isSafeInteger(observedAt) ? observedAt : null,
    scope,
    selection,
    preservation,
    summary,
    payload,
  };

  // Acquire the exclusive record lock BEFORE writing the immutable evidence file so we can
  // validate attachment scope against the current record atomically without leaving orphaned files.
  return await withRecordLock(paths.lockPath, async () => {
    const { record } = await readInvestigation(archiveDir, id, { verifyEvidenceFiles: true });
    if (record.evidence.some((e) => e.evidenceId === safeEvidenceId)) {
      throw new SpireError("EVIDENCE_EXISTS", `Evidence '${safeEvidenceId}' is already linked to '${id}'.`);
    }

    const recordMismatches = findScopeMismatches(scope, record.expectedScope);
    if (recordMismatches.length > 0) {
      throw new SpireError(
        "SCOPE_MISMATCH",
        `Evidence scope does not match current investigation expectedScope (${recordMismatches.map((m) => m.field).join(", ")}).`,
        {
          investigationId: record.id,
          mismatches: recordMismatches,
          expectedScope: record.expectedScope,
          observedScope: scope,
        },
      );
    }
    if (normalizedExpectedScope) {
      const explicitMismatches = findScopeMismatches(scope, normalizedExpectedScope);
      if (explicitMismatches.length > 0) {
        throw new SpireError(
          "SCOPE_MISMATCH",
          `Evidence scope does not match expected scope (${explicitMismatches.map((m) => m.field).join(", ")}).`,
          {
            investigationId: record.id,
            mismatches: explicitMismatches,
            expectedScope: normalizedExpectedScope,
            observedScope: scope,
          },
        );
      }
    }

    // Step 1: Write immutable evidence file FIRST (atomic, fsynced, write-once) while holding the lock.
    // An interruption before Step 2 leaves no dangling reference in record.json.
    const evPath = paths.evidencePath(safeEvidenceId);
    const { sha256 } = await writeImmutableJson(evPath, evidenceDocument);

    const reference = {
      evidenceId: safeEvidenceId,
      kind,
      label: evidenceDocument.label,
      sha256,
      file: `evidence/${safeEvidenceId}.json`,
      capturedAt,
      observedAt: evidenceDocument.observedAt,
      scope,
      selection,
      preservation,
      summary,
    };

    // Step 2: Append reference and atomically rewrite record.json.
    record.evidence.push(reference);
    if (linkedSeriesAdditions.length > 0) {
      record.linkedSeries = mergeLinkedSeries(record.linkedSeries, linkedSeriesAdditions);
    }
    if (!record.revisions.engine?.engineVersion && scope?.engineVersion && HEX64_RE.test(scope.engineVersion)) {
      record.revisions.engine = {
        engineVersion: scope.engineVersion,
        source: "observed_evidence",
      };
    }
    record.updatedAt = capturedAt;
    record.provenance = computeRecordProvenance(record);
    await atomicWriteJson(paths.recordPath, record);
    return { record, reference, evidence: evidenceDocument, paths };
  });
}

export async function readEvidence(archiveDir, id, evidenceId) {
  const { record, paths } = await readInvestigation(archiveDir, id, { verifyEvidenceFiles: true });
  const safeEvidenceId = validateEvidenceId(evidenceId);
  const ref = record.evidence.find((e) => e.evidenceId === safeEvidenceId) ?? null;
  if (!ref) {
    throw new SpireError("EVIDENCE_NOT_FOUND", `Evidence '${safeEvidenceId}' was not found in investigation '${record.id}'.`);
  }
  const evPath = paths.evidencePath(safeEvidenceId);
  const raw = await readBoundedFileText(evPath, { missingCode: "ARCHIVE_INCOMPLETE" });
  const actualHash = sha256Hex(raw);
  if (actualHash !== ref.sha256) {
    throw new SpireError(
      "ARCHIVE_CORRUPT",
      `Evidence '${safeEvidenceId}' failed SHA-256 integrity verification (expected ${ref.sha256.slice(0, 12)}, got ${actualHash.slice(0, 12)}).`,
      { evidenceId: safeEvidenceId, expectedSha256: ref.sha256, actualSha256: actualHash },
    );
  }
  let parsed;
  try {
    parsed = JSON.parse(raw);
  } catch {
    throw new SpireError("ARCHIVE_CORRUPT", `Evidence '${safeEvidenceId}' is not valid JSON.`);
  }
  if (!parsed || typeof parsed !== "object" || parsed.version !== RESEARCH_EVIDENCE_VERSION) {
    throw new SpireError("ARCHIVE_CORRUPT", `Evidence '${safeEvidenceId}' has an unsupported schema version.`);
  }
  if (parsed.evidenceId !== safeEvidenceId || parsed.investigationId !== record.id || parsed.kind !== ref.kind) {
    throw new SpireError("ARCHIVE_CORRUPT", `Evidence '${safeEvidenceId}' metadata does not match record reference.`);
  }
  return { record, reference: ref, evidence: parsed };
}

export async function listInvestigations(archiveDir, { limit = 50, status = null } = {}) {
  if (!Number.isInteger(limit) || limit < 1 || limit > MAX_LIST_INVESTIGATIONS) {
    throw new SpireError("BAD_ARGS", `limit must be an integer between 1 and ${MAX_LIST_INVESTIGATIONS}.`);
  }
  if (status !== null && status !== undefined && !VALID_INVESTIGATION_STATUSES.includes(status)) {
    throw new SpireError("BAD_ARGS", `status must be one of: ${VALID_INVESTIGATION_STATUSES.join(", ")}.`);
  }
  const root = canonicalPath(archiveDir);
  const investigationsDir = join(root, "investigations");
  let entries;
  try {
    entries = await readdir(investigationsDir, { withFileTypes: true });
  } catch (error) {
    if (error.code === "ENOENT") {
      return {
        archiveDir: root,
        total: 0,
        returned: 0,
        hasMore: false,
        investigations: [],
        malformed: [],
      };
    }
    throw new SpireError("ARCHIVE_IO_ERROR", `Cannot list investigations (${error.code ?? error.message}).`);
  }

  const summaries = [];
  const malformed = [];
  for (const entry of entries) {
    if (!entry.isDirectory() || !ID_RE.test(entry.name)) continue;
    try {
      const { record } = await readInvestigation(root, entry.name, { verifyEvidenceFiles: true });
      if (status && record.status !== status) continue;
      summaries.push({
        id: record.id,
        title: record.title,
        status: record.status,
        createdAt: record.createdAt,
        updatedAt: record.updatedAt,
        hypothesis: record.hypothesis,
        primaryMetric: record.primaryMetric,
        linkedSeriesIds: record.provenance?.resolvedSeriesIds ?? [],
        engineVersions: record.provenance?.resolvedEngineVersions ?? [],
        evidenceCount: record.evidence.length,
        observationCount: record.observations.length,
        hasConclusion: Boolean(record.conclusion),
      });
    } catch (error) {
      malformed.push({
        id: entry.name,
        code: error instanceof SpireError ? error.code : "ARCHIVE_CORRUPT",
        message: error?.message ?? "Malformed investigation record.",
      });
    }
  }

  summaries.sort((a, b) => b.updatedAt - a.updatedAt || b.createdAt - a.createdAt || a.id.localeCompare(b.id));
  const returned = summaries.slice(0, limit);
  return {
    archiveDir: root,
    total: summaries.length,
    returned: returned.length,
    hasMore: summaries.length > returned.length,
    investigations: returned,
    malformed,
  };
}

export async function readJsonInputFile(filePath) {
  if (typeof filePath !== "string" || !filePath.trim()) {
    throw new SpireError("BAD_ARGS", "Missing --input PATH.");
  }
  const absPath = resolve(filePath.trim());
  const raw = await readBoundedFileText(absPath, { missingCode: "BAD_ARGS" });
  try {
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      throw new SpireError("BAD_ARGS", "Input JSON file must contain a JSON object.");
    }
    return parsed;
  } catch (error) {
    if (error instanceof SpireError) throw error;
    throw new SpireError("BAD_ARGS", "Input file is not valid JSON.");
  }
}
