# Upgraded Noxious Fumes Power

`Spire.Content.BoardGame.Powers.NoxiousFumesArea` registers `BGNoxiousFumesAOE`.
At the owner's ordinary start-of-turn window, choose one occupied enemy row
and apply Poison equal to captured Power stacks to its living members and the
Boss once. It composes the shared owner-scoped trigger, living-enemy guard,
row choice and typed area Poison. Additive reapplication affects future captures;
removal preserves already queued abilities. Target choices use current survivors.

Python `powers/noxious_fumes_aoe.py` and the repository discrepancy record
identify the printed chosen-row behavior. The pinned Java
`powers/BGNoxiousFumesAOEPower.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` scales Poison with stacks but applies
it to all enemies, leaving row targeting as a TODO. Elixir carries forward the
recorded printed correction and uses the official selectable post-draw/post-die
start window. Fresh printed-card verification remains pending.

`scripts.port_noxious_fumes_area_fixtures` executes 16 actual Python callbacks
and all 48 legal row choices without scarcity, comparing choices, per-member HP
and Poison, persistent stacks and RNG. Tests round-trip pending choices through
worker exchange and compare exact previews. Native checks cover owner scope,
captured stacks after reapplication/removal, lost rows after enemy defeats,
no capture without living enemies and name-independent mechanics.

A scarce-pool interaction verifies that choosing a row stops previews at the
shared [random allocation boundary](../area_poison.md), then the one actual
token addition queues Distraction once. This follows the user-selected scarcity
convention, not Python's stored-order allocation or an official clarification.

The [single-target Power](noxious_fumes_power.md) remains distinct. The playable
base/upgrade [cards have separate lifecycle evidence](noxious_fumes_card.md). Multiplayer source credit,
prevention and complete run/copy lifecycles remain unsupported.
