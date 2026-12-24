import { createInterface } from "node:readline";
import {
  DAEMON_SCHEMA_VERSION,
  DEFAULT_IPC_TIMEOUT_MS,
  resolveStateDir,
  SpireError,
  statePaths,
} from "./config.mjs";
import { sendIpcRequest, validateIpcParams } from "./ipc.mjs";
import { reproduceComparisonOffline } from "./research_capture.mjs";
import {
  listInvestigations,
  MAX_LIST_INVESTIGATIONS,
  readEvidence,
  readInvestigation,
  resolveArchiveDir,
} from "./research_store.mjs";
import { DEFAULT_STALL_WINDOW_MS, waitForRound } from "./round_wait.mjs";
import { buildErrorResponse } from "./status.mjs";
import {
  DEFAULT_BEHAVIOR_TIMEOUT_MS,
  MAX_BEHAVIOR_TABLE_LIMIT,
  MAX_BEHAVIOR_TIMEOUT_MS,
  VALID_BEHAVIOR_CHARACTERS,
} from "../ui/src/behavior_report.js";
import {
  DEFAULT_ANALYZE_TIMEOUT_MS,
  DEFAULT_REPLAY_TIMEOUT_MS,
  MAX_ANALYZE_EXAMPLE_LIMIT,
  MAX_ANALYZE_FINDING_LIMIT,
  MAX_ANALYZE_LIMIT,
  MAX_ANALYZE_OPPORTUNITY_LIMIT,
  MAX_ANALYZE_SEEDS,
  MAX_ANALYZE_TIMEOUT_MS,
  MAX_REPLAY_TIMEOUT_MS,
  MAX_REPLAY_WINDOW_SIZE,
  VALID_REPLAY_CHARACTERS,
  VALID_REPLAY_PHASES,
} from "../ui/src/replay_report.js";
import {
  MAX_EVENT_LIST_LIMIT,
  MAX_WATCH_LIST_LIMIT,
  MAX_WATCH_POLL_INTERVAL_MS,
  MAX_WATCH_TIMEOUT_MS,
  MIN_WATCH_POLL_INTERVAL_MS,
  MIN_WATCH_TIMEOUT_MS,
  VALID_DECISION_ACTIONS,
  VALID_EVENT_KINDS,
  VALID_EVENT_STATUSES,
  VALID_WATCH_MODES,
  VALID_WATCH_STATUSES,
} from "./watch_store.mjs";

export const MCP_SERVER_INFO = Object.freeze({
  name: "spire-swarm",
  version: "1.0.0",
});

const SUPPORTED_PROTOCOL_VERSIONS = new Set(["2025-03-26", "2024-11-05"]);

const CONTROLLER_TOOL_NAMES = new Set([
  "experiments_launch",
  "experiments_extend",
  "experiments_pause",
  "experiments_resume",
]);

const LAUNCH_CONFIG_SCHEMA = {
  type: "object",
  description: "Normalized launch configuration object (same schema as launch.json).",
  additionalProperties: true,
};

const FOLLOW_UP_BUDGET_SCHEMA = {
  type: "object",
  properties: {
    maxRounds: { type: "integer", minimum: 1 },
    maxRunsPerRound: { type: "integer", minimum: 1 },
    maxTotalRuns: { type: "integer", minimum: 1 },
    maxSimulations: { type: "integer", minimum: 1 },
  },
  required: ["maxRounds", "maxRunsPerRound", "maxTotalRuns", "maxSimulations"],
  additionalProperties: false,
};

const READ_ONLY_TOOLS = [
  {
    name: "swarm_status",
    description: "Inspect the running swarm observer or controller daemon status, scope, connection, and replica coverage.",
    inputSchema: {
      type: "object",
      properties: {},
      additionalProperties: false,
    },
  },
  {
    name: "experiments_list",
    description: "List observed experiment series ordered by latest activity.",
    inputSchema: {
      type: "object",
      properties: {
        limit: { type: "integer", minimum: 1, maximum: 100 },
      },
      additionalProperties: false,
    },
  },
  {
    name: "experiments_show",
    description: "Show bounded per-round training and held-out evaluation progress for one experiment series.",
    inputSchema: {
      type: "object",
      properties: {
        seriesId: { type: "string", minLength: 1, maxLength: 128 },
        limit: { type: "integer", minimum: 1, maximum: 50 },
        beforeRound: { type: "integer", minimum: 1 },
      },
      required: ["seriesId"],
      additionalProperties: false,
    },
  },
  {
    name: "experiments_behavior",
    description: "Read-only training behavior report from verified round analytics rollups.",
    inputSchema: {
      type: "object",
      properties: {
        seriesId: { type: "string", minLength: 1, maxLength: 128 },
        fromRound: { type: "integer", minimum: 1 },
        toRound: { type: "integer", minimum: 1 },
        character: { type: "string", enum: VALID_BEHAVIOR_CHARACTERS },
        minOffers: { type: "integer", minimum: 0 },
        tableLimit: { type: "integer", minimum: 1, maximum: MAX_BEHAVIOR_TABLE_LIMIT },
        timeoutMs: { type: "integer", minimum: 1, maximum: MAX_BEHAVIOR_TIMEOUT_MS },
      },
      required: ["seriesId"],
      additionalProperties: false,
    },
  },
  {
    name: "experiments_preview",
    description: "Validate and project a proposed fresh or resumed experiment launch without signing or publishing.",
    inputSchema: {
      type: "object",
      properties: {
        config: LAUNCH_CONFIG_SCHEMA,
        scheduleLimit: { type: "integer", minimum: 1, maximum: 50 },
      },
      required: ["config"],
      additionalProperties: false,
    },
  },
  {
    name: "rounds_compare",
    description: "Compare two compatible completed development held-out evaluation rounds within a series.",
    inputSchema: {
      type: "object",
      properties: {
        seriesId: { type: "string", minLength: 1, maxLength: 128 },
        baselineRound: { type: "integer", minimum: 1 },
        comparisonRound: { type: "integer", minimum: 1 },
        seed: { type: "integer", minimum: 0 },
      },
      required: ["seriesId", "baselineRound", "comparisonRound"],
      additionalProperties: false,
    },
  },
  {
    name: "rounds_replay",
    description: "Inspect a bounded recorded decision window for one seed in a round.",
    inputSchema: {
      type: "object",
      properties: {
        seriesId: { type: "string", minLength: 1, maxLength: 128 },
        round: { type: "integer", minimum: 1 },
        seed: { type: "integer", minimum: 0 },
        phase: { type: "string", enum: VALID_REPLAY_PHASES },
        cursor: { type: "integer", minimum: 0 },
        windowSize: { type: "integer", minimum: 1, maximum: MAX_REPLAY_WINDOW_SIZE },
        timeoutMs: { type: "integer", minimum: 1, maximum: MAX_REPLAY_TIMEOUT_MS },
      },
      required: ["seriesId", "round", "seed"],
      additionalProperties: false,
    },
  },
  {
    name: "rounds_analyze",
    description: "Run bounded paired replay analysis over compatible completed held-out evaluation rounds.",
    inputSchema: {
      type: "object",
      properties: {
        seriesId: { type: "string", minLength: 1, maxLength: 128 },
        baselineRound: { type: "integer", minimum: 1 },
        comparisonRound: { type: "integer", minimum: 1 },
        limit: { type: "integer", minimum: 1, maximum: MAX_ANALYZE_LIMIT },
        character: { type: "string", enum: VALID_REPLAY_CHARACTERS },
        seeds: {
          type: "array",
          items: { type: "integer", minimum: 0 },
          minItems: 1,
          maxItems: MAX_ANALYZE_SEEDS,
        },
        exampleLimit: { type: "integer", minimum: 1, maximum: MAX_ANALYZE_EXAMPLE_LIMIT },
        exampleOffset: { type: "integer", minimum: 0, description: "Resume examples for findingId at nextExampleOffset." },
        findingId: { type: "string", minLength: 1, description: "Retrieve a specific finding by its reported ID." },
        findingLimit: { type: "integer", minimum: 1, maximum: MAX_ANALYZE_FINDING_LIMIT },
        findingOffset: { type: "integer", minimum: 0 },
        opportunityLimit: { type: "integer", minimum: 1, maximum: MAX_ANALYZE_OPPORTUNITY_LIMIT },
        opportunityOffset: { type: "integer", minimum: 0 },
        timeoutMs: { type: "integer", minimum: 1, maximum: MAX_ANALYZE_TIMEOUT_MS },
      },
      required: ["seriesId", "baselineRound", "comparisonRound"],
      additionalProperties: false,
    },
  },
  {
    name: "rounds_progress",
    description: "Read the current progress projection for a single series and round.",
    inputSchema: {
      type: "object",
      properties: {
        seriesId: { type: "string", minLength: 1, maxLength: 128 },
        round: { type: "integer", minimum: 1 },
      },
      required: ["seriesId", "round"],
      additionalProperties: false,
    },
  },
  {
    name: "rounds_wait",
    description: "Wait for a series round to complete (bounded by timeoutMs and stallMs) without mutating swarm state.",
    inputSchema: {
      type: "object",
      properties: {
        seriesId: { type: "string", minLength: 1, maxLength: 128 },
        round: { type: "integer", minimum: 1 },
        timeoutMs: { type: "integer", minimum: 1, maximum: 86_400_000 },
        stallMs: { type: "integer", minimum: 0, maximum: 86_400_000 },
      },
      required: ["seriesId", "round", "timeoutMs"],
      additionalProperties: false,
    },
  },
  {
    name: "watches_create",
    description: "Create a durable daemon-owned watch for a scoped series and round.",
    inputSchema: {
      type: "object",
      properties: {
        watchId: { type: "string", minLength: 1, maxLength: 128 },
        seriesId: { type: "string", minLength: 1, maxLength: 128 },
        round: { type: "integer", minimum: 1 },
        pollIntervalMs: { type: "integer", minimum: MIN_WATCH_POLL_INTERVAL_MS, maximum: MAX_WATCH_POLL_INTERVAL_MS },
        timeoutMs: { type: "integer", minimum: MIN_WATCH_TIMEOUT_MS, maximum: MAX_WATCH_TIMEOUT_MS },
        stallMs: { type: "integer", minimum: 0, maximum: MAX_WATCH_TIMEOUT_MS },
        mode: { type: "string", enum: VALID_WATCH_MODES },
        unattendedOptIn: { type: "boolean" },
        followUpBudget: FOLLOW_UP_BUDGET_SCHEMA,
        label: { type: "string", maxLength: 256 },
      },
      required: ["seriesId", "round"],
      additionalProperties: false,
    },
  },
  {
    name: "watches_list",
    description: "List daemon-owned round watches.",
    inputSchema: {
      type: "object",
      properties: {
        status: { type: "string", enum: VALID_WATCH_STATUSES },
        seriesId: { type: "string", minLength: 1, maxLength: 128 },
        limit: { type: "integer", minimum: 1, maximum: MAX_WATCH_LIST_LIMIT },
      },
      additionalProperties: false,
    },
  },
  {
    name: "watches_show",
    description: "Inspect one daemon-owned watch and its persisted events.",
    inputSchema: {
      type: "object",
      properties: {
        watchId: { type: "string", minLength: 1, maxLength: 128 },
      },
      required: ["watchId"],
      additionalProperties: false,
    },
  },
  {
    name: "watches_cancel",
    description: "Cancel an active daemon-owned watch without affecting the swarm experiment.",
    inputSchema: {
      type: "object",
      properties: {
        watchId: { type: "string", minLength: 1, maxLength: 128 },
        reason: { type: "string", maxLength: 512 },
      },
      required: ["watchId"],
      additionalProperties: false,
    },
  },
  {
    name: "events_list",
    description: "List durable watch and controller budget rejection events.",
    inputSchema: {
      type: "object",
      properties: {
        watchId: { type: "string", minLength: 1, maxLength: 128 },
        status: { type: "string", enum: VALID_EVENT_STATUSES },
        kind: { type: "string", enum: VALID_EVENT_KINDS },
        actionableOnly: { type: "boolean" },
        pendingOnly: { type: "boolean" },
        limit: { type: "integer", minimum: 1, maximum: MAX_EVENT_LIST_LIMIT },
      },
      additionalProperties: false,
    },
  },
  {
    name: "events_decide",
    description: "Record one deduplicated follow-up decision for an actionable event (defaults to interactive recommendation).",
    inputSchema: {
      type: "object",
      properties: {
        eventId: { type: "string", minLength: 1, maxLength: 128 },
        watchId: { type: "string", minLength: 1, maxLength: 128 },
        action: { type: "string", enum: VALID_DECISION_ACTIONS },
        summary: { type: "string", maxLength: 2048 },
        recommendation: { type: "object", additionalProperties: true },
        launchConfig: LAUNCH_CONFIG_SCHEMA,
        consumerId: { type: "string", minLength: 1, maxLength: 128 },
      },
      required: ["eventId", "action"],
      additionalProperties: false,
    },
  },
  {
    name: "research_list",
    description: "List local archived research investigations offline without requiring a running daemon.",
    inputSchema: {
      type: "object",
      properties: {
        limit: { type: "integer", minimum: 1, maximum: MAX_LIST_INVESTIGATIONS },
        status: { type: "string", enum: ["planned", "active", "completed", "archived"] },
      },
      additionalProperties: false,
    },
  },
  {
    name: "research_show",
    description: "Read a local archived investigation record (and optionally one verified immutable evidence file) offline.",
    inputSchema: {
      type: "object",
      properties: {
        id: { type: "string", minLength: 1, maxLength: 128 },
        evidenceId: { type: "string", minLength: 1, maxLength: 128 },
      },
      required: ["id"],
      additionalProperties: false,
    },
  },
  {
    name: "research_reproduce",
    description: "Recompute and verify an archived paired comparison completely offline against saved inputs.",
    inputSchema: {
      type: "object",
      properties: {
        id: { type: "string", minLength: 1, maxLength: 128 },
        evidenceId: { type: "string", minLength: 1, maxLength: 128 },
      },
      required: ["id"],
      additionalProperties: false,
    },
  },
];

const CONTROLLER_TOOLS = [
  {
    name: "experiments_launch",
    description: "Launch a budget-bounded experiment series through the designated controller daemon with an explicit requestId.",
    inputSchema: {
      type: "object",
      properties: {
        requestId: { type: "string", minLength: 1, maxLength: 128 },
        config: LAUNCH_CONFIG_SCHEMA,
      },
      required: ["requestId", "config"],
      additionalProperties: false,
    },
  },
  {
    name: "experiments_extend",
    description: "Extend a completed controller-authorized series by additional rounds with an explicit requestId.",
    inputSchema: {
      type: "object",
      properties: {
        seriesId: { type: "string", minLength: 1, maxLength: 128 },
        rounds: { type: "integer", minimum: 1, maximum: 1000 },
        requestId: { type: "string", minLength: 1, maxLength: 128 },
      },
      required: ["seriesId", "rounds", "requestId"],
      additionalProperties: false,
    },
  },
  {
    name: "experiments_pause",
    description: "Pause a controller-authorized series with an explicit requestId.",
    inputSchema: {
      type: "object",
      properties: {
        seriesId: { type: "string", minLength: 1, maxLength: 128 },
        requestId: { type: "string", minLength: 1, maxLength: 128 },
      },
      required: ["seriesId", "requestId"],
      additionalProperties: false,
    },
  },
  {
    name: "experiments_resume",
    description: "Resume a controller-paused series with an explicit requestId.",
    inputSchema: {
      type: "object",
      properties: {
        seriesId: { type: "string", minLength: 1, maxLength: 128 },
        requestId: { type: "string", minLength: 1, maxLength: 128 },
      },
      required: ["seriesId", "requestId"],
      additionalProperties: false,
    },
  },
];

function toolResult(payload) {
  return {
    content: [{ type: "text", text: JSON.stringify(payload) }],
    structuredContent: payload,
    isError: payload?.ok === false,
  };
}

function normalizeObjectArgs(rawArgs) {
  if (rawArgs === undefined || rawArgs === null) return {};
  if (typeof rawArgs !== "object" || Array.isArray(rawArgs)) {
    throw new SpireError("BAD_REQUEST", "Tool arguments must be a JSON object.");
  }
  return rawArgs;
}

export function createMcpToolHandler({
  socketPath,
  archiveDir = null,
  enableController = false,
  ipcRequest = (action, { params, timeoutMs } = {}) => sendIpcRequest(socketPath, action, { params, timeoutMs }),
} = {}) {
  const resolvedArchiveDir = archiveDir ? resolveArchiveDir(archiveDir) : resolveArchiveDir(null);
  const tools = enableController ? [...READ_ONLY_TOOLS, ...CONTROLLER_TOOLS] : [...READ_ONLY_TOOLS];
  const toolMap = new Map(tools.map((t) => [t.name, t]));

  async function callTool(name, rawArgs) {
    if (CONTROLLER_TOOL_NAMES.has(name) && !enableController) {
      return toolResult(buildErrorResponse(
        "CONTROLLER_DISABLED",
        `Tool '${name}' is disabled in read-only MCP mode. Start the MCP server with --enable-controller to expose controller mutations.`,
      ));
    }
    if (!toolMap.has(name)) {
      const err = new Error(`Unknown MCP tool: ${String(name)}`);
      err.jsonRpcCode = -32601;
      throw err;
    }

    try {
      const args = normalizeObjectArgs(rawArgs);

      if (name === "swarm_status") {
        if (Object.keys(args).length > 0) {
          throw new SpireError("BAD_REQUEST", "swarm_status does not accept arguments.");
        }
        return toolResult(await ipcRequest("status"));
      }

      if (name === "experiments_list") {
        const params = validateIpcParams("experiments.list", args);
        return toolResult(await ipcRequest("experiments.list", { params }));
      }

      if (name === "experiments_show") {
        const params = validateIpcParams("experiments.show", args);
        return toolResult(await ipcRequest("experiments.show", { params }));
      }

      if (name === "experiments_behavior") {
        const params = validateIpcParams("experiments.behavior", args);
        const timeoutMs = (params.timeoutMs ?? DEFAULT_BEHAVIOR_TIMEOUT_MS) + 15_000;
        return toolResult(await ipcRequest("experiments.behavior", { params, timeoutMs }));
      }

      if (name === "experiments_preview") {
        const params = validateIpcParams("experiments.preview", args);
        return toolResult(await ipcRequest("experiments.preview", { params }));
      }

      if (name === "rounds_compare") {
        const params = validateIpcParams("rounds.compare", args);
        return toolResult(await ipcRequest("rounds.compare", { params }));
      }

      if (name === "rounds_replay") {
        const params = validateIpcParams("rounds.replay", args);
        const timeoutMs = (params.timeoutMs ?? DEFAULT_REPLAY_TIMEOUT_MS) + 15_000;
        return toolResult(await ipcRequest("rounds.replay", { params, timeoutMs }));
      }

      if (name === "rounds_analyze") {
        const params = validateIpcParams("rounds.analyze", args);
        const timeoutMs = (params.timeoutMs ?? DEFAULT_ANALYZE_TIMEOUT_MS) + 20_000;
        return toolResult(await ipcRequest("rounds.analyze", { params, timeoutMs }));
      }

      if (name === "rounds_progress") {
        const params = validateIpcParams("rounds.progress", args);
        return toolResult(await ipcRequest("rounds.progress", { params }));
      }

      if (name === "rounds_wait") {
        const unknown = Object.keys(args).filter((k) => !["seriesId", "round", "timeoutMs", "stallMs"].includes(k));
        if (unknown.length > 0) {
          throw new SpireError("BAD_REQUEST", `rounds_wait contains unsupported fields: ${unknown.sort().join(", ")}.`);
        }
        const progressParams = validateIpcParams("rounds.progress", {
          seriesId: args.seriesId,
          round: args.round,
        });
        if (!Number.isInteger(args.timeoutMs) || args.timeoutMs < 1 || args.timeoutMs > 86_400_000) {
          throw new SpireError("BAD_REQUEST", "timeoutMs must be an integer between 1 and 86400000.");
        }
        let stallMs = DEFAULT_STALL_WINDOW_MS;
        if (args.stallMs !== undefined && args.stallMs !== null) {
          if (!Number.isInteger(args.stallMs) || args.stallMs < 0 || args.stallMs > 86_400_000) {
            throw new SpireError("BAD_REQUEST", "stallMs must be an integer between 0 and 86400000.");
          }
          stallMs = args.stallMs;
        }
        const payload = await waitForRound({
          seriesId: progressParams.seriesId,
          round: progressParams.round,
          timeoutMs: args.timeoutMs,
          stallMs,
          poll: ({ timeoutMs }) => ipcRequest("rounds.progress", {
            params: progressParams,
            timeoutMs: timeoutMs ?? DEFAULT_IPC_TIMEOUT_MS,
          }),
        });
        return toolResult(payload);
      }

      if (name === "watches_create") {
        if (args.mode === "unattended" && !enableController) {
          throw new SpireError(
            "CONTROLLER_DISABLED",
            "Unattended watch mode requires starting the MCP server with --enable-controller.",
          );
        }
        const params = validateIpcParams("watches.create", args);
        return toolResult(await ipcRequest("watches.create", { params }));
      }

      if (name === "watches_list") {
        const params = validateIpcParams("watches.list", args);
        return toolResult(await ipcRequest("watches.list", { params }));
      }

      if (name === "watches_show") {
        const params = validateIpcParams("watches.show", args);
        return toolResult(await ipcRequest("watches.show", { params }));
      }

      if (name === "watches_cancel") {
        const params = validateIpcParams("watches.cancel", args);
        return toolResult(await ipcRequest("watches.cancel", { params }));
      }

      if (name === "events_list") {
        const params = validateIpcParams("events.list", args);
        return toolResult(await ipcRequest("events.list", { params }));
      }

      if (name === "events_decide") {
        if (args.action === "launch" && !enableController) {
          throw new SpireError(
            "CONTROLLER_DISABLED",
            "Follow-up launch execution is disabled in read-only MCP mode. Start the MCP server with --enable-controller.",
          );
        }
        const params = validateIpcParams("events.decide", args);
        const timeoutMs = params.action === "launch" ? 45_000 : DEFAULT_IPC_TIMEOUT_MS;
        return toolResult(await ipcRequest("events.decide", { params, timeoutMs }));
      }

      if (name === "research_list") {
        const unknown = Object.keys(args).filter((k) => !["limit", "status"].includes(k));
        if (unknown.length > 0) {
          throw new SpireError("BAD_REQUEST", `research_list contains unsupported fields: ${unknown.sort().join(", ")}.`);
        }
        const result = await listInvestigations(resolvedArchiveDir, {
          limit: args.limit ?? 50,
          status: args.status ?? null,
        });
        return toolResult({
          ok: true,
          schemaVersion: DAEMON_SCHEMA_VERSION,
          ...result,
        });
      }

      if (name === "research_show") {
        const unknown = Object.keys(args).filter((k) => !["id", "evidenceId"].includes(k));
        if (unknown.length > 0) {
          throw new SpireError("BAD_REQUEST", `research_show contains unsupported fields: ${unknown.sort().join(", ")}.`);
        }
        if (typeof args.id !== "string" || !args.id.trim()) {
          throw new SpireError("BAD_ARGS", "id must be a non-empty string.");
        }
        if (args.evidenceId !== undefined && args.evidenceId !== null) {
          const { record, reference, evidence } = await readEvidence(resolvedArchiveDir, args.id.trim(), args.evidenceId);
          return toolResult({
            ok: true,
            schemaVersion: DAEMON_SCHEMA_VERSION,
            archiveDir: resolvedArchiveDir,
            record,
            reference,
            evidence,
          });
        }
        const { record } = await readInvestigation(resolvedArchiveDir, args.id.trim(), { verifyEvidenceFiles: true });
        return toolResult({
          ok: true,
          schemaVersion: DAEMON_SCHEMA_VERSION,
          archiveDir: resolvedArchiveDir,
          record,
        });
      }

      if (name === "research_reproduce") {
        const unknown = Object.keys(args).filter((k) => !["id", "evidenceId"].includes(k));
        if (unknown.length > 0) {
          throw new SpireError("BAD_REQUEST", `research_reproduce contains unsupported fields: ${unknown.sort().join(", ")}.`);
        }
        if (typeof args.id !== "string" || !args.id.trim()) {
          throw new SpireError("BAD_ARGS", "id must be a non-empty string.");
        }
        const result = await reproduceComparisonOffline(resolvedArchiveDir, args.id.trim(), {
          evidenceId: args.evidenceId ?? null,
        });
        return toolResult({
          schemaVersion: DAEMON_SCHEMA_VERSION,
          archiveDir: resolvedArchiveDir,
          ...result,
        });
      }

      if (name === "experiments_launch") {
        const params = validateIpcParams("experiments.launch", args);
        return toolResult(await ipcRequest("experiments.launch", { params, timeoutMs: 45_000 }));
      }

      if (name === "experiments_extend") {
        const params = validateIpcParams("experiments.extend", args);
        return toolResult(await ipcRequest("experiments.extend", { params, timeoutMs: 45_000 }));
      }

      if (name === "experiments_pause") {
        const params = validateIpcParams("experiments.pause", args);
        return toolResult(await ipcRequest("experiments.pause", { params, timeoutMs: 30_000 }));
      }

      if (name === "experiments_resume") {
        const params = validateIpcParams("experiments.resume", args);
        return toolResult(await ipcRequest("experiments.resume", { params, timeoutMs: 30_000 }));
      }

      const err = new Error(`Unsupported MCP tool: ${name}`);
      err.jsonRpcCode = -32601;
      throw err;
    } catch (error) {
      if (error.jsonRpcCode !== undefined) throw error;
      const code = error instanceof SpireError ? error.code : "INTERNAL_ERROR";
      const message = error?.message ?? "MCP tool execution failed.";
      const details = error instanceof SpireError ? error.details : undefined;
      return toolResult(buildErrorResponse(code, message, {}, details));
    }
  }

  async function handleJsonRpcMessage(message) {
    if (!message || typeof message !== "object" || Array.isArray(message)) {
      return {
        jsonrpc: "2.0",
        id: null,
        error: { code: -32600, message: "Invalid JSON-RPC request." },
      };
    }
    const { id, method, params } = message;
    const isNotification = id === undefined;

    if (message.jsonrpc !== "2.0" || typeof method !== "string") {
      if (isNotification) return null;
      return {
        jsonrpc: "2.0",
        id: id ?? null,
        error: { code: -32600, message: "Invalid JSON-RPC 2.0 envelope." },
      };
    }

    if (method.startsWith("notifications/")) {
      return null;
    }

    try {
      if (method === "initialize") {
        const requested = typeof params?.protocolVersion === "string" ? params.protocolVersion : "2025-03-26";
        const protocolVersion = SUPPORTED_PROTOCOL_VERSIONS.has(requested) ? requested : "2025-03-26";
        return {
          jsonrpc: "2.0",
          id,
          result: {
            protocolVersion,
            capabilities: {
              tools: { listChanged: false },
            },
            serverInfo: MCP_SERVER_INFO,
          },
        };
      }

      if (method === "ping") {
        return { jsonrpc: "2.0", id, result: {} };
      }

      if (method === "tools/list") {
        return {
          jsonrpc: "2.0",
          id,
          result: { tools },
        };
      }

      if (method === "tools/call") {
        if (!params || typeof params !== "object" || typeof params.name !== "string") {
          return {
            jsonrpc: "2.0",
            id,
            error: { code: -32602, message: "tools/call requires a string tool name." },
          };
        }
        const result = await callTool(params.name, params.arguments);
        return { jsonrpc: "2.0", id, result };
      }

      if (isNotification) return null;
      return {
        jsonrpc: "2.0",
        id,
        error: { code: -32601, message: `Method not found: ${method}` },
      };
    } catch (error) {
      if (isNotification) return null;
      return {
        jsonrpc: "2.0",
        id: id ?? null,
        error: {
          code: error.jsonRpcCode ?? -32603,
          message: error?.message ?? "Internal MCP server error.",
        },
      };
    }
  }

  return {
    tools,
    callTool,
    handleJsonRpcMessage,
  };
}

export async function runMcpStdioServer({
  stateDir = null,
  archiveDir = null,
  enableController = false,
  input = process.stdin,
  output = process.stdout,
} = {}) {
  const resolvedStateDir = resolveStateDir(stateDir);
  const paths = statePaths(resolvedStateDir);
  const handler = createMcpToolHandler({
    socketPath: paths.socketPath,
    archiveDir,
    enableController,
  });

  const rl = createInterface({ input, crlfDelay: Infinity });
  let writeQueue = Promise.resolve();
  const send = (obj) => {
    const line = `${JSON.stringify(obj)}\n`;
    writeQueue = writeQueue.then(() => new Promise((resolve, reject) => {
      output.write(line, (err) => (err ? reject(err) : resolve()));
    }));
    return writeQueue;
  };

  for await (const rawLine of rl) {
    const line = rawLine.trim();
    if (!line) continue;
    let parsed;
    try {
      parsed = JSON.parse(line);
    } catch {
      await send({
        jsonrpc: "2.0",
        id: null,
        error: { code: -32700, message: "Parse error: invalid JSON." },
      });
      continue;
    }
    const response = await handler.handleJsonRpcMessage(parsed);
    if (response) {
      await send(response);
    }
  }
  await writeQueue;
}
