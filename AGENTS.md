# Instructions for agents

Deterministic Rust simulator (`sim/`) and browser-native P2P RL swarm (`swarm/`).

- [PROJECT_SPEC.md](PROJECT_SPEC.md) — durable goals, representation principles, and intended architecture
- [README.md](README.md) & [swarm/README.md](swarm/README.md) — setup, operations, and verification commands
- [sim/AGENTS.md](sim/AGENTS.md) — Rust simulator, mechanics wire contract, and WASM facade
- [swarm/AGENTS.md](swarm/AGENTS.md) — OTP-vs-JS ownership, `engine_version` boundary, and swarm architecture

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

Make implementation decisions evident in code and tests. Skip standalone
technical decision records. Keep `PROJECT_SPEC.md` focused on project goals
and constraints. Keep operator instructions in the relevant README. Retire
historical benchmark reports and retain only short notes that explain why an
alternative was set aside.

Capture follow-up ideas in the root `todo.md`. Remove entries as they are
resolved or dropped, with the goal of deleting the file once it is empty.

Commit frequently in small, atomic, verified commits: one logical change per
commit (for example, a spec update, a single module/feature with its tests, or
a focused bug fix) rather than accumulating large multi-step changes
uncommitted. Routine commits for the requested work are already authorized.
Run `git add` and `git commit` as separate commands so each uses its saved
command approval.

For catalog work, verify behavior against its source, add focused behavioral
coverage, and follow the established workflow of separate commits for each
shared behavior or catalog entity. Report what was verified and any remaining
limitations.
