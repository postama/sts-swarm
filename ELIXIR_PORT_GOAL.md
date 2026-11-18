# Elixir simulator port

## Objective and scope

Port the simulator behavior and playable catalog implemented in Python to
Elixir, correcting discrepancies against the board game rules and preserving
known gaps explicitly. This first goal covers the existing Python scope; it
does not require completing the entire board game or starting model training.
Follow PROJECT_SPEC.md and AGENTS.md throughout.

## Rule authority

Use official Slay the Spire: The Board Game rules, errata, and applicable
official clarifications as the source of truth. Identify the edition and
supported player counts and variants when establishing the port inventory.
The Python implementation and Java board game mod are secondary references,
not authorities. Record source provenance, intentional corrections, and
unresolved ambiguities. Do not silently substitute video-game rules.

## Existing catalog provenance

The Python catalog primarily derives from LuaViper's
[StSBoardGameMod](https://github.com/LuaViper/StSBoardGameMod), pinned to commit
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. Imported English localization JSON
supplied names and descriptions; individual Java implementations supplied
details such as timing, targeting, and upgrades. See the
[catalog provenance](spire_rl/game/content/board_game/README.md).

Printed board-game cards and the rulebook resolved selected discrepancies,
but the repository does not document a card-by-card verification against the
printed set. For example, the
[known gameplay gaps](spire_rl/game/content/board_game/known_gameplay_gaps.json)
record that Fire Breathing uses the printed eligible draws and chosen-row
targeting instead of the mod's video-game power behavior.

The port inventory must distinguish mod-derived behavior, behavior checked
against printed or official sources, and unresolved behavior. Python/Java
agreement and replay parity alone do not establish board-game correctness.
Record the evidence for each verification claim; missing printed evidence must
remain explicit rather than being reported as verified.

## Architecture

- Keep immutable definitions, runtime state, rule execution, player-visible
  observations, and model inputs separate. The engine is independent of models.
- Compose definitions from shared typed effects, quantity expressions,
  conditions, targets, triggers, repetition, and ordered sequences. For example,
  damage equal to Block combines ordinary damage with a resource read. Use
  dedicated primitives where distinct rules warrant them; avoid entity-name
  dispatch and an unrestricted scripting language.
- Preserve numerical magnitude and units, effect order, individual hits,
  timing, duration, and damage versus direct HP loss.
- Provide structured definitions and a model-facing interface for observable
  state, legal actions, and relevant immediate action consequences. Derive
  costs, Block consumed, actual HP changes, triggered effects, and defeat from
  the execution rules, rather than maintaining separate arithmetic. Preserve
  mechanics alongside consequences. Exact feature selection remains experimental.
- Keep hidden state and RNG out of observations. Model unknown consequences
  through explicit chance outcomes or reproducible sampling without revealing
  the actual hidden draw order or future random outcomes.
- Support independent immutable simulation states, controlled RNG, reproducible
  replays, and versioned serializable definitions, states, and actions suitable
  for later distributed execution. Add infrastructure when demonstrated needs
  justify it.

## Work sequence

1. Inventory implemented Python mechanics, catalog coverage, known gaps, and
   rule sources. Record a bounded port checklist and replay format. Separate
   confirmed rules from unresolved questions.
2. Establish the Elixir project and compositional core. Verify representative
   damage/Block/HP, draw, trigger, condition, repetition, and sequencing
   interactions before broad catalog conversion.
3. Port the inventory incrementally, with focused behavioral coverage and
   separate commits for each shared behavior or catalog entity. Verify behavior
   against board game sources and document corrections.
4. Verify deterministic replay parity for legal actions, transitions, and
   observations where Python is correct. For intentional corrections, test
   documented rule-based expectations instead. Couple chance outcomes explicitly
   where runtime RNG algorithms differ; distinguish this from seed parity.
5. Verify the model-facing representation and consequence interface, document
   supported behavior and remaining gaps, and run the required checks. Complete
   simulator verification before any supervised or reinforcement training.

## Completion criteria

- Every item in the initial Python inventory is ported and tested, or identified
  as an existing unsupported gap. Newly deferred implemented behavior means the
  port is incomplete unless the user explicitly revises scope.
- Shared mechanics resolve consistently across entity types, with focused tests
  for meaningful interactions and rule corrections.
- Replays verify legal actions, state transitions, observations, and controlled
  chance behavior; independent simulations reproduce their results.
- Mechanic representations preserve behaviorally meaningful distinctions,
  including nested and conditional effects, and are invariant to display-name
  changes. Set ordering does not introduce accidental semantics.
- Computed consequences agree with execution and expose no hidden information.
- Documentation records provenance, intentional differences, unsupported scope,
  how to run verification, and the interface for later learning and workers.
- Passing correctness tests is not presented as evidence of learned transfer.
  Training, policy/value models, MCTS, and self-play remain subsequent work.
