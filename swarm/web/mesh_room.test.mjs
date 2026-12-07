import assert from "node:assert/strict";
import { test } from "node:test";
import { MeshRoom } from "./mesh_room.mjs";
import { encode, protocolVersion, wireMessage } from "./protocol.mjs";

const hello = (peer_id, runtime, engine_version) => ({
  peer_id, runtime, workers: runtime === "control_plane" ? 0 : 1, engine_version,
});

test("rejects mismatched engine hellos before sending a sync inventory", async (t) => {
  const sent = [];
  let connection;
  const webSocket = globalThis.WebSocket;
  globalThis.WebSocket = class {
    static OPEN = 1;
    readyState = 1;
    send() {}
    close() {}
  };
  globalThis.RTCPeerConnection = class {
    constructor() {
      connection = this;
    }
    createDataChannel() {
      return this.channel = { readyState: "open", send: (text) => sent.push(JSON.parse(text)) };
    }
    async createOffer() {}
    async setLocalDescription() {}
    close() {
      this.connectionState = "closed";
    }
  };
  globalThis.addEventListener = globalThis.removeEventListener = () => {};
  t.after(() => {
    globalThis.WebSocket = webSocket;
    delete globalThis.RTCPeerConnection;
    delete globalThis.addEventListener;
    delete globalThis.removeEventListener;
  });

  for (const local of ["control_plane", "popcorn"]) {
    for (const [remote, version] of [["control_plane", "old"], ["popcorn", "old"], ["control_plane", null]]) {
      sent.length = 0;
      const mesh = new MeshRoom({
        url: "ws://localhost/rooms/main", getIceServers: async () => [], replica: new Map(),
        hello: hello("local", local, "current"), rates: () => [], onChange() {},
        apply: () => assert.fail("Incompatible peers must never apply messages"), onError: assert.fail,
      });
      try {
        mesh.rtc.socket.onmessage({ data: JSON.stringify({ type: "peers", peers: ["remote"] }) });
        await new Promise(setImmediate);
        const body = hello("remote", remote, version);
        const data = version ? encode(wireMessage("hello", body)) :
          JSON.stringify({ ...body, type: "hello", protocol_version: protocolVersion });
        await connection.channel.onmessage({ data });
        assert.deepEqual(sent, [wireMessage("hello", hello("local", local, "current"))]);
        assert.equal(connection.connectionState, "closed");
        assert.deepEqual(mesh.rtc.connections(), []);
        assert.equal(mesh.ready.size, 0);
        assert.equal(mesh.engineMismatch, true);
      } finally {
        await mesh.enqueue(() => {});
        mesh.close();
      }
    }
  }
});

test("sync pauses above the channel buffer limit and disarms its timeout before the batch write", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout", "setInterval"] });
  const remote = "remote";
  const local = "local";
  const sent = [];
  const channel = Object.assign(new EventTarget(), {
    readyState: "open",
    bufferedAmount: 0,
    send(data) {
      const message = JSON.parse(data);
      sent.push(message.type);
      if (message.type === "result") this.bufferedAmount = 256 * 1024 + 1;
    },
  });
  t.mock.property(globalThis, "WebSocket", class {
    static OPEN = 1;
    readyState = 1;
    send() {}
    close() {}
  });
  const connection = {
    createDataChannel: () => channel, async createOffer() {}, async setLocalDescription() {},
    close() { this.closed = true; },
  };
  globalThis.RTCPeerConnection = class { constructor() { return connection; } };
  globalThis.addEventListener = globalThis.removeEventListener = () => {};
  t.after(() => {
    delete globalThis.RTCPeerConnection;
    delete globalThis.addEventListener;
    delete globalThis.removeEventListener;
  });

  const results = new Map([0, 1].map((chunk_index) => [chunk_index, wireMessage("result", {
    manifest_id: "test", chunk_index, peer_id: remote, digest: "a".repeat(64),
    summary: { count: 1, wins: 1, losses: 0, truncated: 0, hp: 1, decisions: 1, act_ii: 0, act_iii: 0,
          total_floors: 2, combats: 1, combat_wins: 1, combat_hp: 1, combat_deck_size: 10, card_claims: 0, card_skips: 0 },
  })]));
  const replica = new Map([["test", {
    manifest: { type: "manifest", id: "test", chunk_count: 2 },
    lifecycle: { status: "active", revision: 0 }, results, leases: () => [],
  }]]);
  const write = Promise.withResolvers();
  const writes = [];
  const transfers = [];
  let changes = 0;
  const mesh = new MeshRoom({
    url: "ws://localhost/rooms/main", getIceServers: async () => [], replica,
    hello: hello(local, "control_plane", "test"), rates: () => [], onChange: () => changes++, onError: assert.fail,
    blobs: { receive: (_peer, message) => transfers.push(message), disconnect() {} },
    apply(message, cache) { cache.messages.push(message); },
    persistSync(messages) { writes.push(messages); return write.promise; },
  });
  const receive = (message) => channel.onmessage({ data: encode(message) });
  try {
    mesh.rtc.socket.onmessage({ data: JSON.stringify({ type: "peers", peers: [remote] }) });
    await new Promise(setImmediate);
    await receive(wireMessage("hello", hello(remote, "control_plane", "test")));
    await receive(wireMessage("sync", { manifests: { test: { status: "active", revision: 0, completed: "00", trained: false } } }));
    assert.deepEqual(sent, ["hello", "sync", "result"]);

    for (const lastType of ["result", "presence"]) {
      channel.bufferedAmount = 0;
      channel.dispatchEvent(new Event("bufferedamountlow"));
      await new Promise(setImmediate);
      assert.equal(sent.at(-1), lastType);
    }
    assert.deepEqual(sent, ["hello", "sync", "result", "result", "sync_done", "presence"]);
    await receive(results.get(0));
    await receive(results.get(1));
    const syncing = receive(wireMessage("sync_done", {}));
    await new Promise(setImmediate);
    assert.deepEqual(writes, [[...results.values()]]);
    assert.equal(mesh.applyingSync, true);
    t.mock.timers.tick(16_000);
    assert.equal(connection.closed, undefined);
    assert.equal(mesh.ready.size, 0);
    write.resolve();
    await syncing;
    assert.equal(mesh.ready.size, 1);
    assert.equal(mesh.applyingSync, false);

    const beforeTransfer = changes;
    const digest = "a".repeat(64);
    const request = wireMessage("blob_request", { digest });
    const part = wireMessage("blob_part", { digest, index: 0, parts: 1, data: "AA==" });
    await receive(request);
    await receive(part);
    assert.deepEqual(transfers, [request, part]);
    assert.equal(changes, beforeTransfer);
  } finally {
    write.resolve();
    mesh.close();
  }
});
