---
name: work-todo
description: >-
  Complete an item from this project's todo.md backlog. Use when asked to work
  on a named item or to choose and carry out a backlog item.
---

# Work a Backlog Item

Read `todo.md` and the applicable repo guidance. Follow the user's selection
when given. When asked to choose, pick one valuable item with satisfied
prerequisites and a verifiable stopping point. Use the item's intended outcome
to decide what to deliver.

- **Implementation.** Deliver verified atomic commits. If the item calls for
  measurement as an acceptance check, include that evidence.
- **Code-changing experiment.** Measure an experimental change to inform a
  decision. Record the baseline revision and commit the variant on an isolated
  branch so the comparison can be reproduced.
- **Parameter-only experiment.** Use existing tools at a fixed code
  revision. Record the exact settings and inputs for each run. Isolate runs
  when shared state could affect the result.

For either experiment, report the revisions, commands, relevant conditions,
results, and recommendation. Choose controls and repetitions that fit the
question. Treat landing an experimental variant as a separate decision.

Use `orca-paired-worktree` when requested, or for code work where an independent
implementer and reviewer would materially help. Pass the selected item and its
acceptance criteria to the coordinator. Otherwise carry out the item directly.

Update the ignored `todo.md` in the project's root checkout once the outcome is
known. Remove resolved items, keep unfinished items actionable, and record any
follow-up supported by the result.
