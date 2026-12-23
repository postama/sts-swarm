# Monitoring and recording retrieval

Run from `swarm/` with a production build and Chrome installed.

```sh
MIX_OS_CONCURRENCY_LOCK=0 node web/build_deploy.mjs
node web/monitoring_bench.mjs --skip-build --output /tmp/swarm-monitoring.json
node web/monitoring_bench.mjs --skip-build --views background,experiments,swarm,diagnostics \
  --slots 1,2 --simulations 16 --warmup 60 --duration 60 --repetitions 2 \
  --output /tmp/swarm-monitoring-search.json
```

Each trial creates a fresh Chrome profile and independent contributor storage.
The harness launches a signed full-run campaign with seed 101 and a fresh
model, then settles the requested view and waits for warm-up. It takes CDP
and completed-result snapshots at the boundaries of the measured window.
Captured windows contain no screenshots or viewport changes. Alternate passes
reverse scenario order. Run on an otherwise quiet host, and repeat if result
counts vary meaningfully. Keep the JSON output outside the repository.

Use `--views idle,connected` for control-only app and mesh costs.
Use `--slots 1` or `--slots 1,2` to compare remote capacity, and
`--local-slots 1` to add compute in the administrator browser. Record those
runs in separate outputs. Background is a real hidden Chrome tab under the
headless test flags, which disable background timer and renderer throttling.
The benchmark measures the administrator page's renderer task, script, layout,
and style duration. Chrome's counters overlap. Heap, DOM nodes, and event
listeners are endpoint observations. Worker, GPU, network, and system costs
require separate measurement. A renderer task duration divided by the
window length is the fraction of the window spent on measured renderer tasks.

The campaign uses self-play only during comparable windows. Completion rate
counts accepted run summaries visible to the administrator, including any
delivery lag. Use the endpoint worker counts, connections, and training
progress to reject unsuitable comparisons. Matching endpoint capacity is a
necessary check and brief mid-window changes can still occur. Evaluation and
learning have different workloads and should have their own timed runs.

## Browser and control ownership

The browser session projects OTP metadata into experiment and capacity
snapshots. App captures a bounded 60-second history from those snapshots.
Swarm and contributor views use that history and local worker status.
Contribution workers own execution and publish completion rates. Chart.js
instances belong to mounted charts and are destroyed with those charts.
Snapshot construction walks known experiments, results, and active leases.
Keep the direct projection. Matched self-play trials spent about 1–1.5% of
elapsed time on administrator renderer tasks, which gave little reason to
add a cache and invalidation layer. Training and evaluation were outside
those windows.

## Retrieval ownership

OTP Session schedules prefetch and owns retention. OTP BlobCoordinator owns
waiter deadlines, deduplication, peer selection, and retries. The browser
data plane observes requests, ordered valid parts, hash checks, and IndexedDB
writes. A subsequent request starts a new displayed attempt. The attempt event
reports the request itself. A peer disconnect is observable independently. A caller can close its replay immediately while OTP
continues work for any other waiters under its existing deadlines.

The session serializes replay jobs and delegates reconstruction to the
existing replay worker. The page can see when bytes become available to the
worker pipeline. Its preparation label covers the final byte check and
gameplay reconstruction. Optional model audit has separate model retrieval
and audit labels and keeps ordinary playback available. Pair analysis exposes
one current stage and retains compact aggregate findings. Expanded Swarm
diagnostics samples current operations locally. Counts are distinct digests
per purpose and a shared transfer can contribute to more than one purpose.

Chrome transfer fixtures hold and release genuine recording messages on the
local DataChannels. Node fixtures inject corrupt bytes and quota failure and
exercise concurrent callers and cancellation. Screenshots are outside timed
monitoring windows.

```sh
SWARM_WORKSPACE_ARTIFACTS=/tmp/swarm-workspace \
  node web/swarm_workspace_test.mjs --headless --skip-build
```

## Physical-device procedure

1. Use an already authorized, reachable deployment and a private test room.
   Record its engine version and the browser and OS version, hardware class,
   power source, and network path for each device. Keep room details, keys,
   tokens, and invite URLs out of results.
2. Use one desktop administrator and a second physical computer with one
   contributor slot. Verify the same experiment and a ready connection on
   both. Add a phone or tablet observer. For a separate trial, enable one
   contributor slot on the mobile device if its device budget allows it.
3. Use fresh experiments with the same seed range, character, model settings,
   search settings, and slot counts for comparisons. Warm up for at least
   60 seconds. Record accepted result counts and per-peer contributions at
   both ends of each equal-length wall-clock window. Save phase and connection
   counts and repeat alternating the foreground page and expanded diagnostics.
   Exclude intervals with changed capacity from UI-impact comparisons.
4. Record time to open Swarm, select a peer, and open both an uncached and
   cached recording. Note the displayed retrieval stages. Use remote
   DevTools for page metrics when available, and record when it is attached.
   Keep screenshots and manual profile captures outside throughput intervals.
5. Repeat with the observer backgrounded, then with the contributor
   backgrounded and its screen locked. Record the precise transition and
   reopen times, ready peer counts, missing results, and time to resume.
   In a separate recovery trial, disconnect and restore the contributor's
   network and check whether accepted results and transfer progress recover.
6. For thermal or battery comparisons, fix brightness, power mode, network,
   slot count, and workload. Run matched foreground/idle or locked blocks
   long enough for a useful OS reading. Record elapsed time, charge change,
   throughput over successive intervals, and OS thermal or power readings
   if exposed. Record device-level measurements separately from Chrome
   renderer measurements.

The local harness uses one physical host. Its mobile viewports verify layout.
A genuine physical trial requires external hardware and the user’s authorized
network and deployment.
