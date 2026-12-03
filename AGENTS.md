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

Keep PROJECT_SPEC.md at a high level. Update it when the user establishes or
revises a durable design decision, and distinguish decisions from open
experiments. Keep implementation details, progress counts, and task logs in more
appropriate places.

Commit frequently in small, atomic, verified commits: one logical change per
commit (for example, a spec update, a single module/feature with its tests, or
a focused bug fix) rather than accumulating large multi-step changes
uncommitted. Routine commits for the requested work are already authorized.
Stage and commit them directly without asking for confirmation. Run the
relevant verification checks (`mix test` and
`mix format --check-formatted` from `elixir/` for simulator changes, and from
`ml/` for ML pipeline changes) before committing.

For catalog work, verify behavior against its source, add focused behavioral
coverage, and follow the established workflow of separate commits for each
shared behavior or catalog entity. Report what was verified and any remaining
limitations.
