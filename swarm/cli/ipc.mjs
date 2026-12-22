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
import { buildErrorResponse } from "./status.mjs";

export const ALLOWED_IPC_ACTIONS = new Set(["ping", "status", "reconnect", "stop"]);

export function validateIpcRequest(line) {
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
  if (keys.some((key) => key !== "action" && key !== "version")) {
    throw new SpireError("BAD_REQUEST", "IPC request contains unsupported fields.");
  }
  if (parsed.version !== undefined && parsed.version !== DAEMON_SCHEMA_VERSION) {
    throw new SpireError("BAD_REQUEST", `Unsupported IPC protocol version: ${parsed.version}.`);
  }
  if (typeof parsed.action !== "string" || !ALLOWED_IPC_ACTIONS.has(parsed.action)) {
    throw new SpireError("BAD_REQUEST", "Unsupported daemon action.");
  }
  return { action: parsed.action, version: DAEMON_SCHEMA_VERSION };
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
          socket.end(serializeBoundedResponse(buildErrorResponse(error.code ?? "BAD_REQUEST", error.message)));
        }
        return;
      }

      Promise.resolve()
        .then(() => onAction(request))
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

export function sendIpcRequest(socketPath, action, { timeoutMs = DEFAULT_IPC_TIMEOUT_MS } = {}) {
  return new Promise((resolve, reject) => {
    const socket = createConnection({ path: socketPath });
    let buffer = Buffer.alloc(0);
    let settled = false;

    const done = (fn, value) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      socket.destroy();
      fn(value);
    };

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
      socket.write(`${JSON.stringify({ version: DAEMON_SCHEMA_VERSION, action })}\n`);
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
