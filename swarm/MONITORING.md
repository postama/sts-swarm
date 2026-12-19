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

## Same-host baseline

Chrome 159.0.8154.108 ran on an Apple M4 Pro with 12 logical CPUs and 24 GiB
RAM. The baseline used commit `bbb85c20`, a 60-second warm-up and one
60-second sample per view, targeting two contributors with one and two slots.
It used one search simulation per decision and a 1,024-run round.

| View | Renderer tasks (ms) | Accepted runs | Advertised slots at window edges |
| --- | ---: | ---: | --- |
| Idle administrator | 12 | 0 | 0 → 0 |
| Background experiments | 232 | 76 | 1 → 0 |
| Foreground experiments | 345 | 96 | 1 → 0 |
| Swarm | 204 | 0 | 0 → 0 |
| Expanded diagnostics | 109 | 0 | 0 → 0 |

The active trials in this baseline lost contributors. Treat their renderer
samples as observations under reduced load. Training impact requires an
equivalent campaign phase and healthy contributor capacity. The 16-simulation
workload reduces the rate of result traffic and permits longer self-play
windows while preserving the same seed and configuration across views.

## Matched monitoring trials

The diagnostics build ran two passes of the 16-simulation campaign. All
eight 60-second windows started and ended with the three expected slots
advertised. Timing was taken from the administrator page. Some windows
overlapped separate local correctness suites or capacity probes. The
spread between the two Swarm samples illustrates why a single count gives
weak evidence about view-specific training impact.

| View | Renderer tasks (ms), pass 1 / 2 | Accepted runs, pass 1 / 2 |
| --- | ---: | ---: |
| Background experiments | 713 / 787 | 230 / 232 |
| Foreground experiments | 847 / 887 | 213 / 226 |
| Swarm | 744 / 626 | 183 / 224 |
| Expanded diagnostics | 625 / 708 | 225 / 231 |

These trials spent about 1.0–1.5% of elapsed time in measured administrator
renderer tasks. Expanded diagnostics stayed within the same range as the
collapsed view. Repeat counts varied within individual views. This sample
size and the overlapping local tests leave the effect of page activity on
self-play throughput uncertain.

A quiet-host check on the final application repeated background and
expanded diagnostics with 60 seconds of warm-up and 60 seconds of
measurement. Both views had three healthy slots at both endpoints.

| View | Renderer tasks (ms) | Accepted runs | Runs from 1-slot / 2-slot contributor |
| --- | ---: | ---: | ---: |
| Background experiments | 760 | 231 | 82 / 149 |
| Expanded diagnostics | 702 | 230 | 82 / 148 |

The observed difference was one accepted run. The result supports similar
throughput in this particular self-play comparison. It leaves throughput
during training and held-out evaluation open. The 1-simulation baseline and
16-simulation monitoring trials answer different questions. Use the
same-workload capacity probes below to compare the VM ceiling.

## Browser and control ownership

The browser session projects OTP metadata into experiment and capacity
snapshots. App captures a bounded 60-second history from those snapshots.
Swarm and contributor views use that history and local worker status.
Contribution workers own execution and publish completion rates. Chart.js
instances belong to mounted charts and are destroyed with those charts.
Snapshot construction still walks known experiments, results and active
leases. The measured renderer fractions left that path without evidence
for a new cache or invalidation layer.

## Control VM capacity

A 1,024-run round at one simulation per decision reproduced control VM
failures on both contributors after hundreds of accepted results. The runtime
reported `eheap_alloc` while attempting a 3,332,104-byte allocation with a
128 MiB desktop ceiling. At that point the contributor could show stale slots
and connected state. A fatal exit now stops local work and clears live
capacity, leaves stored research available after reload, and shows a reload
action. The Chrome workspace suite injects a runtime failure and verifies
reconnection through that action.

The same 60-second warm-up and 15-second capacity probe retained all three
slots with a 256 MiB desktop ceiling. The original failure reproduced with
0 slots at both endpoints. The follow-up had 743 accepted results at the
start and 930 at the end. Other local tests ran during the probe. Use the counts as capacity evidence. Popcorn starts with
64 MiB of shared WASM memory and can grow up to the ceiling. The additional
desktop headroom can increase peak memory in large rooms. The mobile ceiling
is 64 MiB, and larger mobile rooms require physical testing.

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

## Retrieval and endurance evidence

In the workspace suite, a late observer received a genuine campaign
recording after an injected response hold. The hold lasted about 3.3 seconds,
during which OTP issued a new request. After release, the browser reached
the IndexedDB put after 16 ms, committed within 1 ms, and sent the worker
message about 0.5 ms later. The worker message to visible replay took about
289 ms. Reopening from local storage took about 104 ms with the same UI
polling. That last measure includes reconstruction and differs from restarting
an already open playback. The release-to-write interval combines transport,
reassembly and hash verification. UI-ready timings include up to one
100 ms poll interval.

The workspace suite completed a 48-run self-play round, a signed learning
report and three held-out evaluations with a compute-free administrator
and independent one- and two-slot contributors. It exercised desktop
light and dark themes, tablet, a standard mobile viewport and a short
mobile viewport. It also verified that
a canceled viewer could reopen while the OTP transfer remained in flight and
that an injected quota failure surfaced clearly and could be retried.
The campaign suite covered cancellation behind a busy replay worker, partial
pair coverage, both completed evaluation traces, and behavioral analysis.
One analysis pass processed 16 pairs in 1.02 seconds with roughly 6.1 MiB of
renderer heap after garbage collection.

The mesh endurance suite synchronized 1,023 results in one transaction,
recovered a lost offer, and exercised TURN refresh and skewed leases. Compute
endurance rotated stalled and disconnected transfers and trained two
concurrent series. Twelve active view and replay cycles reused the cached recording without a
peer request. The administrator renderer heap sample went from 4.0 to
4.7 MiB after GC while the campaign and its retained records changed. At a
matched expanded-panel state across twelve idle cycles, listener counts
were 41 and 40, DOM nodes were 1,189 and 971, and the post-GC renderer heap
went from 3.2 to 3.6 MiB. These short renderer samples leave long-term
and whole-browser memory behavior open.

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
