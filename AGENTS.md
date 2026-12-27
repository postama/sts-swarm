# Instructions for agents

Read [PROJECT_SPEC.md](PROJECT_SPEC.md) before planning or changing this project.
Use it to understand the goals, architectural boundaries, and representation
principles. Read the README and relevant code and tests to establish what is
actually implemented; the specification describes the intended system.

Follow the current user request. The long-term scope in the specification is
not an instruction to resume paused work or expand the current task. Explicit
user instructions take precedence over these project documents.

Preserve the shared structured mechanics representation, meaningful numerical
inputs, and deterministic simulator. Before changing an effect or its encoding,
consider both execution and model inputs, including relationships with existing
mechanics. Do not infer learned understanding from encoder shape tests.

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
Keep `todo.md` local and never commit it.

Commit frequently in small, atomic, verified commits: one logical change per
commit (for example, a spec update, a single module/feature with its tests, or
a focused bug fix) rather than accumulating large multi-step changes
uncommitted. Routine commits for the requested work are already authorized.
Run `git add` and `git commit` as separate commands so each uses its saved
command approval. Run the relevant verification checks (`cargo test` from
`sim/` for simulator changes, and `mix test` and
`mix format --check-formatted` from `swarm/` for Elixir changes)
before committing.

For shell commands in the Codex sandbox, set `MIX_OS_CONCURRENCY_LOCK=0` on
every Mix invocation from the first attempt in `swarm/`.
For example, run `MIX_OS_CONCURRENCY_LOCK=0 mix test` or
`MIX_OS_CONCURRENCY_LOCK=0 mix format --check-formatted`. Mix can build and
run this project inside the sandbox without its local TCP build lock.
Serialize Mix commands that can write to the same build directory. Treat
`failed to subscribe to Mix events using TCP` as informational when the
command succeeds. Keep routine Mix commands in the sandbox and do not
request escalation for Mix's local TCP lock or event subscription.

Run `mix format` as a standalone command from the relevant Mix project.
When formatting specific files, pass their paths as literal arguments.

For catalog work, verify behavior against its source, add focused behavioral
coverage, and follow the established workflow of separate commits for each
shared behavior or catalog entity. Report what was verified and any remaining
limitations.
