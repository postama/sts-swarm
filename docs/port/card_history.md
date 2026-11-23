# Card history and cost identity

Card definitions expose both their effective `cost` expression and a distinct
`printed_cost`. Fixed literal and X definitions infer their printed value;
dynamic cost definitions can provide an explicit fixed/X value. Blood for Blood
and Masterful Stab carry their Python base costs of three and zero while their
effective cost expressions still depend on combat HP-loss history. A generic
dynamic probe can leave printed metadata unknown (`nil`) rather than invent a
base cost. Every currently registered board-game definition has known metadata.

Printed values are typed Energy quantities or an unwaived X-cost structure.
Waivers, Retain discounts, current resources and card payment do not rewrite
them. Mechanics and worker exchange preserve both meanings without changing
Codec development schema versions. Shared parameterized source fixtures read
the actual Python definitions for both variants of conditional, fixed and X
examples. Native tests also exercise conditional changes and a live free-card
Power while retaining the printed values.

## Clarified Doppelganger cost match

Python's `_last_copyable_card_at_cost` compares the historical definition's
base `cost` field directly. Thus Blood for Blood matches three even after HP
loss makes its own cost ability reduce it to one. Official v2.30 p.18 says a
card's own cost-changing ability can still apply in discard. The imported
Doppelganger text refers to Energy cost without explicitly resolving that
distinction. The user clarified that the copied card uses what it would cost
the copying player to play it: Blood for Blood therefore uses the Silent's own
HP-loss history. Native lookup must evaluate the copy's current cost rules in
that player's context, rather than always match Python's printed three. This
resolves the policy; the history-copy selector and execution still need to be
connected and verified.

## Completed-play history

`CardHistory` captures the immutable original definition when `CardPlay.begin`
starts a physical or transient play. Completion records that snapshot in a
global chronological list for the current board-game player turn. This retains
the definition even if the current catalog copy upgrades before a suspended
play finishes. Costs, bodies, traits and copy eligibility remain structured
data; the history ID only identifies a record. Transient copies keep their
noncopyable flags and finish before the physical original in a multiplier.
The recorder also accepts an explicit nonphysical definition for future virtual
history sources; Shiv history is not connected by this commit.

Active snapshots are private worker data. Completed public history exposes
the full mechanics, owner and source-copy reference, without RNG. The shared
turn reset clears completed history while retaining deterministic monotonic
IDs, and refuses an unfinished active play. Worker validation checks snapshot
ownership, normalized definitions, chronological unique IDs and the counter.
No Codec development schema versions were changed.

The shared Python generator's 96 actual `PlayCard` scenarios compare completed
simple Attack/Skill/Power/X definitions in all orders with copyable/replayable
variations and a history-only exception. It retains source printed-cost query
results without selecting that unresolved native policy. Native scenarios also
verify a suspended play whose current physical definition upgrades, copy-before-
original history, global two-player ordering, hidden active snapshots, turn
reset, worker round trips and malformed records.

The source records some card-effect stages before their pending nested choices
finish. The native list records full lifecycle completion, consistent with its
existing completed-card facts; the simple source fixtures do not establish
parity for those nested timing cases. History lookup and copying still need to
resolve any observable ordering discrepancy against written rules rather than
silently treating this recorder as proof of full Doppelganger behavior.

```sh
python -m scripts.port_card_policy_fixtures --printed-costs blood_for_blood masterful_stab strike_red skewer --output elixir/test/fixtures/printed_costs.json
python -m scripts.port_card_policy_fixtures --history --output elixir/test/fixtures/card_history.json
```
