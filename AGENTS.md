# Instructions for agents

Deterministic Rust simulator (`sim/`) and browser-native P2P RL swarm (`swarm/`).

- [README.md](README.md) — durable design principles, architecture, setup, and verification commands
- [swarm/README.md](swarm/README.md) — swarm setup, deploy, verification, and links to subdirectory READMEs (`cli/`, `web/`, `ui/`, `signaling/`)
- [todo.md](todo.md) — local follow-up backlog; remove entries as they are resolved or dropped, with the goal of deleting the file once it is empty
- [sim/AGENTS.md](sim/AGENTS.md) — Rust simulator, mechanics wire contract, and WASM facade
- [swarm/AGENTS.md](swarm/AGENTS.md) — OTP-vs-JS ownership, `engine_version` boundary, and Rust WASM, Popcorn, and WebGPU entry points

Start cross-runtime lookups at the linked entry points. Delegate broad
read-only discovery across several modules to a disposable subagent and ask
for the owning files, symbols, and tests. Use targeted local searches when the
entry point or message name is already known.

Treat code simplicity and low code volume as primary goals. Prefer the smallest,
most direct design that satisfies the requirement: reuse existing modules,
helpers, and paths instead of re-implementing the same logic in a new place, and
introduce focused shared abstractions when they genuinely eliminate duplication
or simplify callers (avoiding speculative or single-use indirection). Delete
obsolete branches, backwards-compatibility shims, and superseded "training
wheel" code paths instead of hiding them behind flags or config options. Writing
or restoring focused code for a future experiment is cheap; leaving behind dead
paths, duplicated logic, stale workarounds, and complex branching is expensive
and error-prone. During implementation and review, actively challenge
unnecessary code and duplication, and recommend or apply refactors that leave
the codebase smaller and clearer.

Keep one canonical test layer per invariant. `spire_core` owns simulator rules,
mechanics, features/tensors, and search invariants; use `spire_wasm` only for
native/WASM boundary parity. ExUnit tests in `swarm/test/*_test.exs` own swarm
protocol, validation, `engine_version`, and OTP state machines/coordination.
Fast Node unit tests own pure JavaScript and host-side invariants:
`swarm/ui/src/*.test.js` for UI transforms/projections, and
`swarm/web/*.test.mjs`, `swarm/signaling/*.test.mjs`, and
`swarm/cli/*.test.mjs` for their respective runtime logic. In `swarm/web/`,
`*.test.mjs` are Node unit tests; `*_test.mjs` are Chrome E2E tests, reserved
for browser-only boundaries (WebRTC, IndexedDB, Service Workers, Web Workers,
WASM/WebGPU, DOM/PWA wiring, and headless observer/controller integration).
Keep Chrome coverage to one happy path and one failure path per browser
boundary; do not add exhaustive invalid-input matrices or repeat invariants
owned by lower layers. Extend existing table-driven or parameterized cases,
and update, merge, or delete superseded or duplicate tests instead of
appending parallel tests for each change.

Run `npm --prefix swarm run jscpd` after installing swarm npm dependencies.
CI checks exact clones across JavaScript, Svelte, Elixir, and Rust in `swarm/`
and `sim/`. The root [configuration](.jscpd.json) sets 12 lines and 100 tokens
as the minimum clone size and caps duplicated lines at 1% across both trees.
Build outputs, vendored dependencies, and fixture artifacts are excluded.

Skip standalone technical decision records. Keep [README.md](README.md) focused
on durable goals and constraints, and keep operator/module details in the
relevant subdirectory README. Retire historical benchmark reports and retain
only short notes that explain why an alternative was set aside.

Commit frequently in small, atomic, verified commits—one logical change per
commit. Routine commits for the requested work are already authorized; run
`git add` and `git commit` as separate commands for saved command approvals.
