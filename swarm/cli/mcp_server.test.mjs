import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { test } from "node:test";
import {
  buildRoundsCompareInputsReport,
  buildRoundsCompareReport,
} from "../ui/src/observer_reports.js";
import { captureCompareEvidence } from "./research_capture.mjs";
import { createInvestigation } from "./research_store.mjs";
import { serveIpcStub } from "./test/ipc_stub.mjs";

const SPIRE_BIN = join(import.meta.dirname, "..", "bin", "spire");
const ENGINE_A = "e".repeat(64);
const ADMIN_A = "a".repeat(64);
const MODEL_1 = "1".repeat(64);
const MODEL_2 = "2".repeat(64);

function makeEvalEntry(seriesId, round, floors, model) {
  const manifest = {
    id: `${seriesId}:r${round}:eval`,
    series_id: seriesId,
    round,
    rounds: 4,
    phase: "eval",
    eval_panel: "development",
    workload: "campaign_self_play",
    character: "all",
    ascension: 0,
    simulations: 4,
    width: 16,
    heads: 2,
    layers: 1,
    learning_rate: 0.003,
    start_seed: 1_000_000,
    eval_start_seed: 1_000_000,
    eval_runs: floors.length,
    chunk_count: floors.length,
    chunk_size: 1,
    model_revision: model,
    engine_version: ENGINE_A,
    created_at: 1_700_000_000_000 + round * 10_000,
    signature: `sig-${seriesId}-r${round}`,
  };
  const results = floors.map((f, chunk_index) => ({
    manifest_id: manifest.id,
    chunk_index,
    peer_id: "peer-1",
    digest: `${round}${String(chunk_index).padStart(63, "0")}`,
    summary: {
      count: 1,
      wins: 0,
      losses: 1,
      truncated: 0,
      hp: 0,
      decisions: 30,
      act_ii: Number(f >= 8),
      act_iii: 0,
      total_floors: f,
      combats: f,
      combat_wins: Math.max(0, f - 1),
      combat_hp: f * 8,
      combat_deck_size: f * 10,
      card_claims: f,
      card_skips: 1,
    },
  }));
  return { manifest, lifecycle: { status: "active", revision: 0 }, results, training: null };
}

class StdioMcpClient {
  constructor(args) {
    this.child = spawn(process.execPath, [SPIRE_BIN, "mcp", "serve", ...args], {
      stdio: ["pipe", "pipe", "pipe"],
    });
    this.stderr = "";
    this.child.stderr.on("data", (chunk) => {
      this.stderr += chunk.toString("utf8");
    });
    this.pending = new Map();
    this.nextId = 1;
    this.exitPromise = new Promise((resolve) => this.child.once("exit", (code) => resolve(code)));
    this.child.on("exit", (code) => {
      for (const waiter of this.pending.values()) waiter.reject(new Error(`MCP child exited (${code}): ${this.stderr}`));
      this.pending.clear();
    });
    this.rl = createInterface({ input: this.child.stdout, crlfDelay: Infinity });
    this.rl.on("line", (line) => {
      if (!line.trim()) return;
      const msg = JSON.parse(line);
      const waiter = this.pending.get(msg.id);
      if (waiter) {
        this.pending.delete(msg.id);
        waiter.resolve(msg);
      }
    });
  }

  request(method, params) {
    const id = this.nextId++;
    const payload = { jsonrpc: "2.0", id, method, ...(params !== undefined ? { params } : {}) };
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.child.stdin.write(`${JSON.stringify(payload)}\n`);
    });
  }

  notify(method, params) {
    const payload = { jsonrpc: "2.0", method, ...(params !== undefined ? { params } : {}) };
    this.child.stdin.write(`${JSON.stringify(payload)}\n`);
  }

  async close() {
    this.child.stdin.end();
    await this.exitPromise;
    this.rl.close();
  }
}

test("stdio MCP server defaults to read-only tools and serves offline archive reads and reproduction", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-mcp-unit-"));
  const stateDir = join(dir, "state");
  const archiveDir = join(dir, "archive");
  try {
    // Seed a real offline archive with a reproducible comparison
    await createInvestigation(archiveDir, {
      id: "inv-mcp-offline",
      title: "Offline MCP reproduction test",
      hypothesis: "Round 2 outperforms round 1.",
      expectedScope: { room: "main", admin: ADMIN_A, engineVersion: ENGINE_A },
    });
    const replica = {
      experiments: [
        makeEvalEntry("series-mcp", 1, [5, 6, 7, 8], MODEL_1),
        makeEvalEntry("series-mcp", 2, [7, 8, 9, 10], MODEL_2),
      ],
    };
    const scope = { origin: "http://127.0.0.1:8787", room: "main", admin: ADMIN_A, engineVersion: ENGINE_A };
    await captureCompareEvidence({
      archiveDir,
      investigationId: "inv-mcp-offline",
      ipcRequest: async (action, params) => {
        if (action === "rounds.compare") {
          return { ok: true, observedAt: 1_700_000_500_000, scope, ...buildRoundsCompareReport(replica, params).report };
        }
        if (action === "rounds.compare_inputs") {
          return { ok: true, observedAt: 1_700_000_500_010, scope, ...(await buildRoundsCompareInputsReport(replica, params)).report };
        }
        throw new Error(`Unexpected action ${action}`);
      },
      params: { seriesId: "series-mcp", baselineRound: 1, comparisonRound: 2 },
    });

    const client = new StdioMcpClient(["--state-dir", stateDir, "--archive-dir", archiveDir]);
    try {
      const init = await client.request("initialize", {
        protocolVersion: "2025-03-26",
        capabilities: {},
        clientInfo: { name: "test-client", version: "1.0.0" },
      });
      assert.equal(init.result.protocolVersion, "2025-03-26");
      assert.equal(init.result.serverInfo.name, "spire-swarm");
      client.notify("notifications/initialized");

      const ping = await client.request("ping");
      assert.deepEqual(ping.result, {});

      const list = await client.request("tools/list");
      const names = list.result.tools.map((t) => t.name);
      assert.ok(names.includes("swarm_status"));
      assert.ok(names.includes("experiments_list"));
      assert.ok(names.includes("rounds_compare"));
      assert.ok(names.includes("rounds_replay"));
      assert.ok(names.includes("rounds_analyze"));
      assert.ok(names.includes("watches_create"));
      assert.ok(names.includes("events_list"));
      assert.ok(names.includes("events_decide"));
      assert.ok(names.includes("research_list"));
      assert.ok(names.includes("research_show"));
      assert.ok(names.includes("research_reproduce"));

      // Controller mutations & excluded admin ops are NOT exposed in read-only mode
      assert.ok(!names.includes("experiments_launch"));
      assert.ok(!names.includes("experiments_extend"));
      assert.ok(!names.includes("experiments_pause"));
      assert.ok(!names.includes("experiments_resume"));
      assert.ok(!names.includes("provision_controller"));
      assert.ok(!names.includes("swarm_start"));
      assert.ok(!names.includes("swarm_stop"));

      // Calling a controller mutation in read-only mode returns CONTROLLER_DISABLED
      const blockedLaunch = await client.request("tools/call", {
        name: "experiments_launch",
        arguments: { requestId: "r1", config: {} },
      });
      assert.equal(blockedLaunch.result.isError, true);
      assert.equal(blockedLaunch.result.structuredContent.error.code, "CONTROLLER_DISABLED");

      for (const [name, args] of [
        ["watches_create", { mode: " unattended ", seriesId: "s1", round: 1 }],
        ["events_decide", { eventId: "e1", action: " launch " }],
      ]) {
        const blocked = await client.request("tools/call", { name, arguments: args });
        assert.equal(blocked.result.isError, true, name);
        assert.equal(blocked.result.structuredContent.error.code, "CONTROLLER_DISABLED", name);
      }

      const invalidCompare = await client.request("tools/call", {
        name: "rounds_compare",
        arguments: { seriesId: "s1", baselineRound: 2, comparisonRound: 2 },
      });
      assert.equal(invalidCompare.result.isError, true);
      assert.equal(invalidCompare.result.structuredContent.error.code, "INVALID_COMPARISON");
      const invalidAnalyze = await client.request("tools/call", {
        name: "rounds_analyze",
        arguments: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, extra: true },
      });
      assert.equal(invalidAnalyze.result.isError, true);
      assert.equal(invalidAnalyze.result.structuredContent.error.code, "BAD_REQUEST");
      const oversizedBehavior = await client.request("tools/call", {
        name: "experiments_behavior",
        arguments: { seriesId: "s1", fromRound: 1, toRound: 51 },
      });
      assert.equal(oversizedBehavior.result.isError, true);
      assert.equal(oversizedBehavior.result.structuredContent.error.code, "RANGE_TOO_LARGE");

      // Calling an excluded/unknown tool returns JSON-RPC -32601
      const unknown = await client.request("tools/call", {
        name: "provision_controller",
        arguments: {},
      });
      assert.equal(unknown.error.code, -32601);

      // Offline archive list, show, and reproduce work without a running daemon!
      const resList = await client.request("tools/call", { name: "research_list", arguments: {} });
      assert.equal(resList.result.isError, false);
      assert.equal(resList.result.structuredContent.total, 1);
      assert.equal(resList.result.structuredContent.investigations[0].id, "inv-mcp-offline");

      const resShow = await client.request("tools/call", {
        name: "research_show",
        arguments: { id: "inv-mcp-offline" },
      });
      assert.equal(resShow.result.isError, false);
      assert.equal(resShow.result.structuredContent.record.title, "Offline MCP reproduction test");

      const resRepro = await client.request("tools/call", {
        name: "research_reproduce",
        arguments: { id: "inv-mcp-offline" },
      });
      assert.equal(resRepro.result.isError, false);
      assert.equal(resRepro.result.structuredContent.offline, true);
      assert.equal(resRepro.result.structuredContent.verified, true);
      assert.equal(resRepro.result.structuredContent.matchedPairs, 4);
      assert.equal(client.stderr, "");
    } finally {
      await client.close();
    }
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});



test("controller MCP exposes gated tools and forwards replay bounds and daemon budget errors", async () => {
  const dir = await mkdtemp(join("/tmp", "spmcp-"));
  const stateDir = join(dir, "state");
  const stub = await serveIpcStub(join(stateDir, "run", "d.sock"), async (request) => ["rounds.analyze", "rounds.wait"].includes(request.action)
    ? { ok: true, action: request.action, params: request.params }
    : { ok: false, error: { code: "BUDGET_EXCEEDED", message: `Budget rejected ${request.action}.` } });
  const client = new StdioMcpClient(["--state-dir", stateDir, "--enable-controller"]);
  try {
    await client.request("initialize", {
      protocolVersion: "2025-03-26", capabilities: {}, clientInfo: { name: "test-client", version: "1" },
    });
    client.notify("notifications/initialized");
    const tools = await client.request("tools/list");
    const names = tools.result.tools.map(({ name }) => name);
    assert.ok(names.includes("experiments_launch"));
    assert.ok(names.includes("experiments_pause"));

    const badReplay = await client.request("tools/call", {
      name: "rounds_replay",
      arguments: { seriesId: "s1", round: 1, seed: 1, windowSize: 101 },
    });
    assert.equal(badReplay.result.isError, true);
    assert.equal(badReplay.result.structuredContent.error.code, "BAD_REQUEST");

    const waitParams = { seriesId: "s1", round: 2, timeoutMs: 1200, stallMs: 400 };
    const waited = await client.request("tools/call", { name: "rounds_wait", arguments: waitParams });
    assert.equal(waited.result.isError, false);
    assert.deepEqual(waited.result.structuredContent, {
      ok: true, action: "rounds.wait", params: waitParams,
    });

    const analyzeWithoutCharacter = await client.request("tools/call", {
      name: "rounds_analyze",
      arguments: { seriesId: "s1", baselineRound: 1, comparisonRound: 2 },
    });
    assert.equal(analyzeWithoutCharacter.result.isError, false);
    assert.deepEqual(analyzeWithoutCharacter.result.structuredContent.params, {
      seriesId: "s1", baselineRound: 1, comparisonRound: 2,
    });

    const rejectedLaunch = await client.request("tools/call", {
      name: "experiments_launch",
      arguments: {
        requestId: "mcp-budget-1",
        config: { launchMode: "fresh", initSeed: 1, rounds: 1, runsPerRound: 1, evalRuns: 1, simulations: 1 },
      },
    });
    assert.equal(rejectedLaunch.result.isError, true);
    assert.equal(rejectedLaunch.result.structuredContent.error.code, "BUDGET_EXCEEDED");
  } finally {
    await client.close();
    await stub.close();
    await rm(dir, { recursive: true, force: true });
  }
});
