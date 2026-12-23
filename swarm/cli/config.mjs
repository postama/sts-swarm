import { webcrypto } from "node:crypto";
import { lstatSync, readlinkSync, realpathSync, statSync } from "node:fs";
import { readFile, stat } from "node:fs/promises";
import { homedir } from "node:os";
import { dirname, isAbsolute, join, resolve } from "node:path";
import { fromHex, validRoom } from "../web/protocol.mjs";

export const DAEMON_SCHEMA_VERSION = 1;
export const MAX_IPC_REQUEST_BYTES = 16 * 1024;
export const MAX_IPC_RESPONSE_BYTES = 256 * 1024;
export const DEFAULT_IPC_TIMEOUT_MS = 30_000;
export const MAX_UNIX_SOCKET_PATH_BYTES = 100;

const hex64 = /^[0-9a-f]{64}$/;
const hex96 = /^[0-9a-f]{96}$/;
const allowedConfigKeys = new Set([
  "mode",
  "origin",
  "room",
  "admin",
  "engineVersion",
  "signaling",
  "ice",
  "inviteFile",
  "profileDir",
  "chrome",
  "limits",
]);
export const REQUIRED_LIMIT_KEYS = Object.freeze([
  "maxRounds",
  "maxRunsPerRound",
  "maxTotalRuns",
  "maxSimulations",
  "maxConcurrentSeries",
]);
const allowedLimitKeys = new Set(REQUIRED_LIMIT_KEYS);

export class SpireError extends Error {
  constructor(code, message, details = undefined) {
    super(message);
    this.name = "SpireError";
    this.code = code;
    this.details = details;
  }
}

export function redactSecret(message, secret = null) {
  let text = typeof message === "string" ? message : String(message ?? "");
  if (secret) text = text.split(secret).join("[redacted]");
  text = text.replace(/([?&]invite=)[^&\s#]+/gi, "$1[redacted]");
  if (text.length > 512) text = `${text.slice(0, 509)}...`;
  return text;
}

export function canonicalPath(targetPath) {
  let cursor = resolve(targetPath);
  const missing = [];
  const seen = new Set();
  while (true) {
    try {
      const real = realpathSync(cursor);
      return missing.length ? join(real, ...missing.reverse()) : real;
    } catch (error) {
      if (error.code !== "ENOENT") return resolve(targetPath);
      try {
        if (lstatSync(cursor).isSymbolicLink()) {
          if (seen.has(cursor)) return resolve(targetPath);
          seen.add(cursor);
          const linkTarget = readlinkSync(cursor);
          cursor = resolve(dirname(cursor), linkTarget);
          continue;
        }
      } catch {
        // Not a symlink; walk up to parent.
      }
      const parent = dirname(cursor);
      if (parent === cursor) return resolve(targetPath);
      missing.push(cursor.slice(parent.length).replace(/^\/+/, ""));
      cursor = parent;
    }
  }
}

export function resolveStateDir(cliStateDir) {
  const raw = cliStateDir
    ?? process.env.SPIRE_STATE_DIR
    ?? (process.env.XDG_STATE_HOME
      ? join(process.env.XDG_STATE_HOME, "spire-swarm")
      : join(homedir(), ".local", "state", "spire-swarm"));
  if (typeof raw !== "string" || !raw.trim()) {
    throw new SpireError("INVALID_CONFIG", "State directory path must be a non-empty string.");
  }
  return canonicalPath(raw.trim());
}

export function statePaths(stateDir) {
  const canonicalStateDir = canonicalPath(stateDir);
  const runtimeDir = join(canonicalStateDir, "run");
  const socketPath = join(runtimeDir, "d.sock");
  if (Buffer.byteLength(socketPath) >= MAX_UNIX_SOCKET_PATH_BYTES) {
    throw new SpireError(
      "INVALID_CONFIG",
      `Runtime socket path is too long (${Buffer.byteLength(socketPath)} bytes; max ${MAX_UNIX_SOCKET_PATH_BYTES - 1}). Use a shorter --state-dir.`,
    );
  }
  return {
    stateDir: canonicalStateDir,
    runtimeDir,
    socketPath,
    stateLockPath: join(runtimeDir, "daemon.lock"),
    startupErrorPath: join(runtimeDir, "startup-error.json"),
    runtimeConfigPath: join(runtimeDir, "config.json"),
    controllerStatePath: join(canonicalStateDir, "controller-state.json"),
    watchStatePath: join(canonicalStateDir, "watches-state.json"),
    defaultProfileDir: join(canonicalStateDir, "profile"),
  };
}

export function profileLockPath(profileDir) {
  return join(canonicalPath(profileDir), ".spire-observer.lock");
}

export function resolveChromeExecutable(chromePath) {
  return chromePath ?? process.env.CHROME_BIN ?? (
    process.platform === "darwin"
      ? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
      : "chromium"
  );
}

export async function readInviteFile(inviteFilePath) {
  if (typeof inviteFilePath !== "string" || !inviteFilePath.trim()) {
    throw new SpireError("INVITE_ERROR", "Invite file path must be a non-empty string.");
  }
  let info;
  try {
    info = await stat(inviteFilePath);
  } catch (error) {
    throw new SpireError("INVITE_ERROR", `Cannot read invite file (${error.code ?? "error"}).`);
  }
  if (!info.isFile()) {
    throw new SpireError("INVITE_ERROR", "Invite path must be a regular file.");
  }
  if (typeof process.getuid === "function" && info.uid !== process.getuid()) {
    throw new SpireError("INVITE_ERROR", "Invite file must be owned by the current user.");
  }
  if (process.platform !== "win32" && (info.mode & 0o077) !== 0) {
    throw new SpireError("INVITE_ERROR", "Invite file must not be accessible by group or others (use chmod 600).");
  }
  let raw;
  try {
    raw = await readFile(inviteFilePath, "utf8");
  } catch (error) {
    throw new SpireError("INVITE_ERROR", `Failed to read invite file (${error.code ?? "error"}).`);
  }
  const token = raw.trim();
  if (!token || /\s/.test(token)) {
    throw new SpireError("INVITE_ERROR", "Invite file must contain a single non-empty token.");
  }
  return token;
}

export async function readAdminKeyFile(keyFilePath) {
  if (typeof keyFilePath !== "string" || !keyFilePath.trim()) {
    throw new SpireError("KEY_FILE_ERROR", "Admin key file path must be a non-empty string.");
  }
  let info;
  try {
    info = await stat(keyFilePath);
  } catch (error) {
    throw new SpireError("KEY_FILE_ERROR", `Cannot read admin key file (${error.code ?? "error"}).`);
  }
  if (!info.isFile()) {
    throw new SpireError("KEY_FILE_ERROR", "Admin key path must be a regular file.");
  }
  if (typeof process.getuid === "function" && info.uid !== process.getuid()) {
    throw new SpireError("KEY_FILE_ERROR", "Admin key file must be owned by the current user.");
  }
  if (process.platform !== "win32" && (info.mode & 0o077) !== 0) {
    throw new SpireError("KEY_FILE_ERROR", "Admin key file must not be accessible by group or others (use chmod 600).");
  }
  let raw;
  try {
    raw = await readFile(keyFilePath, "utf8");
  } catch (error) {
    throw new SpireError("KEY_FILE_ERROR", `Failed to read admin key file (${error.code ?? "error"}).`);
  }
  let parsed;
  try {
    parsed = JSON.parse(raw);
  } catch {
    throw new SpireError("KEY_MISMATCH", "Admin key file is not valid JSON.");
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    throw new SpireError("KEY_MISMATCH", "Admin key backup must be a JSON object.");
  }
  const { room, publicKey, privateKey } = parsed;
  if (!validRoom(room)) {
    throw new SpireError("KEY_MISMATCH", "Invalid swarm room in admin key backup.");
  }
  if (typeof publicKey !== "string" || !hex64.test(publicKey)) {
    throw new SpireError("KEY_MISMATCH", "Invalid Ed25519 public key in admin key backup.");
  }
  if (typeof privateKey !== "string" || !hex96.test(privateKey)) {
    throw new SpireError("KEY_MISMATCH", "Invalid Ed25519 private key in admin key backup.");
  }
  try {
    const pubCrypto = await webcrypto.subtle.importKey("raw", fromHex(publicKey), "Ed25519", false, ["verify"]);
    const privCrypto = await webcrypto.subtle.importKey("pkcs8", fromHex(privateKey), "Ed25519", false, ["sign"]);
    const challenge = webcrypto.getRandomValues(new Uint8Array(32));
    const sig = await webcrypto.subtle.sign("Ed25519", privCrypto, challenge);
    const verified = await webcrypto.subtle.verify("Ed25519", pubCrypto, sig, challenge);
    if (!verified) {
      throw new SpireError("KEY_MISMATCH", "Private key does not match the public key in the admin backup.");
    }
  } catch (error) {
    if (error instanceof SpireError) throw error;
    throw new SpireError("KEY_MISMATCH", "Admin key backup failed cryptographic verification.");
  }
  return { room, publicKey, privateKey };
}

export function validateControllerLimits(rawLimits) {
  if (!rawLimits || typeof rawLimits !== "object" || Array.isArray(rawLimits)) {
    throw new SpireError("INVALID_CONFIG", "Controller mode requires an explicit 'limits' object.");
  }
  const unknown = Object.keys(rawLimits).filter((key) => !allowedLimitKeys.has(key));
  if (unknown.length) {
    throw new SpireError("INVALID_CONFIG", `Unexpected controller limit keys: ${unknown.sort().join(", ")}.`);
  }
  const limits = {};
  for (const key of REQUIRED_LIMIT_KEYS) {
    if (!Object.hasOwn(rawLimits, key)) {
      throw new SpireError("INVALID_CONFIG", `Controller limits must specify positive safe integer '${key}'.`);
    }
    const val = rawLimits[key];
    if (!Number.isSafeInteger(val) || val < 1) {
      throw new SpireError("INVALID_CONFIG", `Controller limit '${key}' must be a positive safe integer.`);
    }
    limits[key] = val;
  }
  return limits;
}

export function validateConfigObject(raw, { baseDir, stateDir }) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw new SpireError("INVALID_CONFIG", "Configuration must be a JSON object.");
  }
  if (Object.hasOwn(raw, "invite")) {
    throw new SpireError("INVALID_CONFIG", "Do not place inline invites in config; use inviteFile pointing to a private file.");
  }
  const unknown = Object.keys(raw).filter((key) => !allowedConfigKeys.has(key));
  if (unknown.length) {
    throw new SpireError("INVALID_CONFIG", `Unexpected config keys: ${unknown.sort().join(", ")}.`);
  }

  const mode = raw.mode === undefined ? "observer" : raw.mode;
  if (mode !== "observer" && mode !== "controller") {
    throw new SpireError("INVALID_CONFIG", "Config mode must be 'observer' or 'controller'.");
  }
  let limits = null;
  if (mode === "observer") {
    if (raw.limits !== undefined) {
      throw new SpireError(
        "INVALID_CONFIG",
        "Observer mode does not accept controller workload limits; set mode to 'controller' to enable bounded writes.",
      );
    }
  } else {
    limits = validateControllerLimits(raw.limits);
    if (raw.inviteFile !== undefined && raw.inviteFile !== null) {
      throw new SpireError(
        "INVALID_CONFIG",
        "Controller mode signs its own admission tokens and does not use inviteFile.",
      );
    }
  }

  if (typeof raw.origin !== "string" || !raw.origin.trim()) {
    throw new SpireError("INVALID_CONFIG", "Config requires an explicit app origin (http:// or https://).");
  }
  let originUrl;
  try {
    originUrl = new URL(raw.origin.trim());
  } catch {
    throw new SpireError("INVALID_CONFIG", "Config origin must be a valid http:// or https:// URL.");
  }
  if (!["http:", "https:"].includes(originUrl.protocol) || originUrl.username || originUrl.password) {
    throw new SpireError("INVALID_CONFIG", "Config origin must be an http:// or https:// URL without embedded credentials.");
  }
  if (originUrl.pathname !== "/" || originUrl.search || originUrl.hash) {
    throw new SpireError("INVALID_CONFIG", "Config origin must not include a path, query string, or fragment.");
  }

  const room = typeof raw.room === "string" ? raw.room.trim() : "";
  if (!room || !validRoom(room)) {
    throw new SpireError("INVALID_CONFIG", "Config room must use 1-64 letters, digits, hyphens, or underscores.");
  }
  const admin = typeof raw.admin === "string" ? raw.admin.trim() : "";
  if (!hex64.test(admin)) {
    throw new SpireError("INVALID_CONFIG", "Config admin must be a 64-character lowercase hex Ed25519 public key.");
  }
  const engineVersion = typeof raw.engineVersion === "string" ? raw.engineVersion.trim() : "";
  if (!hex64.test(engineVersion)) {
    throw new SpireError("INVALID_CONFIG", "Config engineVersion must be a 64-character lowercase hex string.");
  }

  let signaling;
  if (raw.signaling !== undefined) {
    if (typeof raw.signaling !== "string" || !raw.signaling.trim()) {
      throw new SpireError("INVALID_CONFIG", "Config signaling must be a ws:// or wss:// URL.");
    }
    let sigUrl;
    try {
      sigUrl = new URL(raw.signaling.trim());
    } catch {
      throw new SpireError("INVALID_CONFIG", "Config signaling must be a valid ws:// or wss:// URL.");
    }
    if (!["ws:", "wss:"].includes(sigUrl.protocol) || sigUrl.username || sigUrl.password) {
      throw new SpireError("INVALID_CONFIG", "Config signaling must be a ws:// or wss:// URL without embedded credentials.");
    }
    signaling = raw.signaling.trim();
  }

  let ice = "";
  if (raw.ice !== undefined) {
    if (typeof raw.ice !== "string") {
      throw new SpireError("INVALID_CONFIG", "Config ice must be a JSON array string.");
    }
    if (raw.ice.trim()) {
      let parsed;
      try {
        parsed = JSON.parse(raw.ice);
      } catch {
        throw new SpireError("INVALID_CONFIG", "Config ice must be a valid JSON array string.");
      }
      if (!Array.isArray(parsed)) {
        throw new SpireError("INVALID_CONFIG", "Config ice must be a JSON array string.");
      }
    }
    ice = raw.ice;
  }

  let inviteFile = null;
  if (raw.inviteFile !== undefined && raw.inviteFile !== null) {
    if (typeof raw.inviteFile !== "string" || !raw.inviteFile.trim()) {
      throw new SpireError("INVALID_CONFIG", "Config inviteFile must be a non-empty file path.");
    }
    inviteFile = isAbsolute(raw.inviteFile.trim())
      ? canonicalPath(raw.inviteFile.trim())
      : canonicalPath(resolve(baseDir, raw.inviteFile.trim()));
  }

  const paths = statePaths(stateDir);
  let profileDir = paths.defaultProfileDir;
  if (raw.profileDir !== undefined && raw.profileDir !== null) {
    if (typeof raw.profileDir !== "string" || !raw.profileDir.trim()) {
      throw new SpireError("INVALID_CONFIG", "Config profileDir must be a non-empty directory path.");
    }
    profileDir = isAbsolute(raw.profileDir.trim())
      ? canonicalPath(raw.profileDir.trim())
      : canonicalPath(resolve(baseDir, raw.profileDir.trim()));
  }

  let chrome = null;
  if (raw.chrome !== undefined && raw.chrome !== null) {
    if (typeof raw.chrome !== "string" || !raw.chrome.trim()) {
      throw new SpireError("INVALID_CONFIG", "Config chrome must be a non-empty executable path.");
    }
    chrome = raw.chrome.trim();
  }

  return {
    mode,
    origin: originUrl.origin,
    room,
    admin,
    engineVersion,
    ...(signaling ? { signaling } : {}),
    ice,
    inviteFile,
    profileDir,
    chrome,
    ...(limits ? { limits } : {}),
  };
}

export async function loadConfigFile(configPath, stateDir) {
  if (typeof configPath !== "string" || !configPath.trim()) {
    throw new SpireError("INVALID_CONFIG", "Missing --config PATH.");
  }
  const absConfig = resolve(configPath);
  let text;
  try {
    text = await readFile(absConfig, "utf8");
  } catch (error) {
    throw new SpireError("INVALID_CONFIG", `Cannot read config file (${error.code ?? "error"}).`);
  }
  let parsed;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new SpireError("INVALID_CONFIG", "Config file is not valid JSON.");
  }
  return validateConfigObject(parsed, { baseDir: dirname(absConfig), stateDir });
}

export function isExistingDirectory(path) {
  try {
    return statSync(path).isDirectory();
  } catch {
    return false;
  }
}
