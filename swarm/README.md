# Popcorn compute proof of concept

This sibling Mix project runs seeded solo board-game simulations through the
same `:spire` APIs on native BEAM and in the browser.

## Toolchain

The Hex lock selects Popcorn **1.0.2** from the `~> 1.0` constraint. The matching
npm package is [@swmansion/popcorn 1.0.2](https://www.npmjs.com/package/@swmansion/popcorn/v/1.0.2).
The browser imports the JavaScript emitted by the Hex cook task, so a separate
npm install is unnecessary. Popcorn requires Elixir 1.19+ and an OTP 29 host for
this locked release. It builds the exported OTP 29.0.6 libraries for the bundled
WASM VM. The local toolchain is Elixir 1.20.5 compiled for OTP 29 and host OTP
29.1.2. Preserve the lock when reproducing the benchmark.

## Native benchmark

Run from `swarm/`.

```sh
MIX_OS_CONCURRENCY_LOCK=0 mix deps.get
MIX_OS_CONCURRENCY_LOCK=0 mix test
MIX_OS_CONCURRENCY_LOCK=0 mix format --check-formatted
MIX_OS_CONCURRENCY_LOCK=0 MIX_ENV=prod mix spire_swarm.bench
```

Both workloads use solo Ironclad at 10 HP. Combat uses the printed starter
deck and one of three seeded Act I encounters. The campaign starts with a
fixed upgraded draft to give the heuristic a chance to exercise later acts.
It generates the printed Acts I–III maps, plays with normal defeat rules,
and advances after each boss while another act is available.
Each rollout has an independent policy RNG with stable action
tie-breaking. This is a lightweight heuristic workload for measuring compute.
The 4,000-decision cap reports truncations separately.

The default batch contains 32 fixed chunks per workload, with 64 combats or
16 campaigns per chunk. Each concurrency replays exactly those chunks. Use
`--chunks N` for a shorter batch and `--out PATH` to export the chunk results
and native timings as JSON. Each chunk contains aggregate counts, total
terminal HP, decisions, and how many campaigns reach Acts II and III. Its SHA-256 digest covers
the ordered records for every seed, including combat turn and enemy HP or
campaign floor, bosses defeated, deck and relic order.
