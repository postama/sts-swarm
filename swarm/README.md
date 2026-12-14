# Spire Swarm

A 100% browser-native, peer-to-peer compute and reinforcement-learning swarm.
Browsers run the deterministic Rust simulator (`spire_wasm`) in Web Workers,
exchange manifests, chunks, models, and experience blobs over WebRTC
DataChannels, and retain the Elixir/OTP/Popcorn (`:spire_swarm`) runtime shell.
Full-Run Self-Play is the sole browser workload and trains Tactical (combat
MCTS) and Strategic (full-run PPO-Clip + GAE) models in Web Workers using pure
`Float32Array` autograd and Adam—with no required native learner or cloud
artifact store.

## Unified Browser App (PWA)

The Svelte 5 + Vite + Tailwind + Chart.js app in `ui/` opens in **compute-free
control mode** by default (`/` or `/control.html`), joining room `main` with a
browser-local Ed25519 admin keypair without booting compute workers or the Rust
simulator:

- **Experiments & Empirical Comparison Lab:** Launch concurrent
  Full-Run Self-Play experiments (`All` 4 characters or a specific character)
  at Ascension `0..13`. Configure model `width`
  (`8..128`), `depth` (`layers`, `1..4`), `heads` (`1..8`), `learning_rate`, optional
  `label`, up to 200 rounds per series, and disjoint paired **Held-out Eval** seeds (run deterministically
  with noise disabled and highest-visit/greedy selection after each round).
  Filter concurrent series by Ascension in **Progress Across Runs**, switch
  between **Held-out Eval** and **Training Self-Play**, and plot **Cumulative Runs**
  or **Elapsed Time**. Export the side-by-side
  **Experiment Comparison** table as Markdown or JSON.
- **Instant Run Inspector:** Click any seed on a completed chunk to
  replay decisions and combat turns directly from recorded public action
  indices (~283 ms), with an optional full model audit that re-runs self-play
  with the pinned model and verifies the exact experience record.
- **Insights:** Inspect aggregated Full-Run Self-Play analytics filtered by
  Ascension, Series, and Character—Decision & Pathing Mix, sortable Cards
  table (Pick Rate %, Offered, Picked, Upgraded, Avg Floors, Win %, and
  offer-weighted Early → Late Δ), Relics, and Top Run-Enders—fetched on demand
  over WebRTC without booting compute workers or the Rust simulator.
- **Swarm:** Monitor worker slots and a 60-second rolling aggregate and
  per-device throughput chart. Opt in to running local Popcorn Web Workers (`N - 1`
  RAM-aware auto-sized slots) or share a **Worker Invite**
  (`/?mode=worker&room=…&admin=…&invite=…`) that pins the room's public key and
  starts compute automatically. Contributors see connection and throughput
  stats, their session's runs and chunks, running experiments, and controls to
  pause or change local worker slots.
- **Settings** (in the header): Match the device theme or choose light or dark,
  configure room/relay/ICE, inspect the engine version, and manage Ed25519
  key backup/import and the local experiment cache.

## Toolchain & Local Development

Requires Rust (with `wasm32-unknown-unknown` target and `wasm-pack`), Elixir 1.19+ / OTP 29 (locked to Popcorn `1.0.2`), and Node.js 22.12+.
On a clean checkout, ensure the Cargo dependency cache is populated (`cargo fetch --manifest-path rust/Cargo.toml`) before running `build_deploy.mjs` (which builds `spire_wasm` with `--offline`).
Run from `swarm/`:

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix deps.get
npm ci --prefix ui
npm ci --prefix signaling
node web/build_deploy.mjs
node web/dev_server.mjs --skip-build --port 8787
```

Open the printed URL for full local WebRTC testing. For UI hot reload, keep
that server running and run `npm run dev --prefix ui` in another terminal.
Cross-origin isolation headers (`COOP: same-origin`, `COEP: require-corp`) are
required for `SharedArrayBuffer` / Popcorn WASM workers.

## Deploy to Cloudflare Workers

From `swarm/`:

```sh
node web/build_deploy.mjs
npx wrangler login
npx wrangler deploy --config signaling/wrangler.toml
```

This deploys the static PWA (with `COOP`/`COEP` headers and an
`engine_version`-keyed Service Worker cache) alongside the hibernatable
SQLite-backed `SignalingRoom` Durable Object for peer discovery and WebRTC
SDP/ICE signaling. The build writes `/engine-version.json` with the compiled
simulator and browser compute fingerprint. The PWA reads it at startup, and
compute peers check it against their WASM runtime before claiming chunks.

### Private Swarm Access

In the admin browser, copy the 64-hex **Ed25519 public key** from **Settings**
and back up the admin keypair. Configure the public key in Cloudflare:

```sh
npx wrangler secret put ALLOWED_ADMIN_KEY --config signaling/wrangler.toml
```

For local Wrangler development, set `ALLOWED_ADMIN_KEY` in
`signaling/.dev.vars` using the same public key. Leave the variable unset to
keep room signaling and same-origin TURN open.

With the key configured, the Worker requires a signed invite for each room
upgrade and same-origin TURN request. Admin browsers sign their own tokens.
Use **Copy Worker Invite** to share a 30-day link for a room. Treat the link as
a bearer credential. The contributor browser saves it for that relay and room
and can reuse it on reload. After it expires, use a fresh link to reconnect.
Changing the configured key invalidates older links for subsequent requests.

### Automatic Same-Origin TURN

Create a TURN key under **Cloudflare Dashboard → Realtime → TURN Server**,
configure secrets, and redeploy:

```sh
npx wrangler secret put TURN_KEY_ID --config signaling/wrangler.toml
npx wrangler secret put TURN_KEY_API_TOKEN --config signaling/wrangler.toml
npx wrangler deploy --config signaling/wrangler.toml
```

`/turn-credentials` enforces same-origin requests (rejecting cross-origin
requests with HTTP 403), issues 24-hour credentials, and clients automatically
refresh credentials after 12 hours (falling back to Cloudflare STUN if
unavailable).

### Optional Cloudflare R2 Storage

Browser self-play uses IndexedDB and WebRTC peer transfers. The standalone
HTTP blob and index endpoints return HTTP 501 by default. To enable them,
bind `SWARM_BLOBS` in `signaling/wrangler.toml` and gate `PUT /blobs/:hash`
appropriately before public exposure.

## Protocol, Persistence & Browser Model

- **Strict `engine_version` isolation:** A compile-time SHA-256 fingerprint
  ([engine_version.ex](lib/spire_swarm/engine_version.ex)) covers `rust/`
  (`spire_core`, `spire_wasm`, `board_game_catalog.json`), the Popcorn worker
  shell (`swarm/lib/spire_swarm/{application,worker}.ex`), and all browser
  model/schema/trainer/experience `.mjs`/`.wasm` files—excluding Svelte UI and
  signaling. Peers reject mismatched `engine_version` handshakes before sync,
  and IndexedDB `v3` (`spire-swarm`) scopes records by
  `[room, publicHex, engine_version]` and prunes superseded engines on load.
  Changes to slicing, search, or manifest validation start a new scope for
  browser peers and cached experiments.
- **Bounded WASM campaign slices:** Each fresh VM advances at most
  `max(4, div(128, simulations))` steps. The private checkpoint keeps live
  game state, in-progress combat, counters, and the dictionary lookup.
  Completed combats, strategic rows, new dictionary entries, and settled
  audit floors accumulate in JavaScript. The final episode is assembled and
  gzipped there, and the Run Inspector audits the exact uncompressed record.
- **Leaderless WebRTC mesh & signed authority:** Protocol v3 signs manifests,
  lifecycle revisions (`active` / `paused` / `canceled`), and training reports
  with Ed25519 over canonical sorted-key JSON. Chunk claims use relative
  `ttl_ms` leases (clock-skew safe), catch-up sync batches IndexedDB writes
  with SCTP backpressure pacing, WebRTC connections use heartbeats, reconnect
  tokens, glare tie-breaking, and a 5-second reconcile loop, and active
  concurrent series share compute slots fairly (fewest busy slots +
  round-robin, prioritizing ready `eval` manifests).
- **Endurance & blob pruning:** Failed self-play chunks retry once on a
  replacement worker before backing off without stopping the pool. Signed
  training reports prune experience blobs outside the replay window while
  retaining recent models and all compact `analytics_revision` rollups. The
  admin eagerly prefetches experience blobs as results arrive and uses
  per-series backoff to prevent head-of-line blocking.
- **Encode-Board-Once Float32 campaign model (`SWC2`):** Both Tactical and
  Strategic models use pre-RMSNorm board attention, catalog-generated 4-character
  vocabularies, sparse action joins (`STI2`), and dynamic `(width, heads, layers,
  learning_rate)` parameters. Tactical uses pure AlphaZero MCTS; Strategic uses
  PPO-Clip (`ε = 0.2`, importance ratio capped at `10`), undiscounted GAE
  (`γ = 1.0, λ = 0.95`), and global L2 gradient clipping (`maxNorm = 5.0`) with
  atomic Float32 Adam updates.
- **Round-rollup analytics (`analytics_revision`):** Each campaign training
  report pins the SHA-256 of a canonical sorted-key JSON rollup (`O(catalog)`
  size per round, independent of run count) served over WebRTC via `PeerBlobs`.

## Pure-AlphaZero Browser Benchmarks & Parity

Measured on Apple M4 Pro (Chrome 158, Popcorn 1.0.2, 4 seeded character
combats at 8 sims and 4 full campaigns at 4 sims):

| Workload | Wall time | Notes |
| --- | ---: | --- |
| 4 character combats (8 sims) | **2.15 s** | 3.67× faster than initial WASM baseline (`7.88 s`); 4/4 wins |
| Full campaign per worker slot (4 sims) | **2.95 s** | 34.5 ms/decision including VM boots & 32-decision slices; 0 `eheap_alloc` |
| Experience wire size (gzip) | **13.5–17.3× smaller** | Shared per-episode token dictionary |
| CPU EXLA parity (max abs error) | **`<= 1.4e-6`** | Forward, loss, analytical gradients, and post-Adam step (`< 1e-4` target) |

## Verification

Run from `swarm/` (headless suites require local Chrome or Chromium; set
`CHROME_BIN` or pass `--chrome PATH` if not in the default macOS/PATH location):

```sh
node web/build_deploy.mjs
MIX_OS_CONCURRENCY_LOCK=0 mix test
MIX_OS_CONCURRENCY_LOCK=0 mix format --check-formatted
node --test signaling/*.test.mjs web/*.test.mjs ui/src/*.test.js
node web/control_test.mjs --headless --skip-build
node web/resilience_test.mjs --headless --skip-build
node web/mesh_endurance_test.mjs --headless
node web/compute_endurance_test.mjs --headless --skip-build
node web/campaign_learn_test.mjs --headless --skip-build
```

## Future Roadmap & Scaling Notes

- **Visual Run Playthrough:** Upgrade the instant Run Inspector with original
  vectorized SVG art (map graph + chosen route highlight, characters/enemies/
  intents, card/relic/potion/status icons, and HP/Block bars).
- **Cooperative Multiplayer (2–4 Players):** Extend the simulator, unified
  parameter-shared models, and swarm self-play/inspector to cooperative 2–4
  player board-game runs.
- **`train_worker.mjs` peak RAM at Act II–III + large rounds:** Holding 3
  Tactical replay rounds in memory can peak at ~750 MB–1.2 GB at 32+ Act II–III
  campaigns/round (the worker terminates cleanly after each round today); if
  scaling to 64–128+ campaigns/round, stream/chunk replay decoding by round.
- **Optional R2 `PUT /blobs/:hash` auth:** Keep `SWARM_BLOBS` unbound unless
  needed; gate `PUT /blobs/:hash` with Cloudflare WAF/Access or signed upload
  tokens before enabling publicly.
- **Cross-runtime float/libm & gzip:** Compare browser inference and training
  numerics against the EXLA parity fixtures. Peers compare content hashes for
  repeated browser self-play.
