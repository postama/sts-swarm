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

## Unresolved Doppelganger cost match

Python's `_last_copyable_card_at_cost` compares the historical definition's
base `cost` field directly. Thus Blood for Blood matches three even after HP
loss makes its own cost ability reduce it to one. Official v2.30 p.18 says a
card's own cost-changing ability can still apply in discard. The imported
Doppelganger text refers to Energy cost without explicitly resolving that
distinction. Which value Doppelganger should match has been raised for
clarification. Retaining both typed values does not select an answer or claim
that the history-copy lifecycle has been completed.

```sh
python -m scripts.port_card_policy_fixtures --printed-costs blood_for_blood masterful_stab strike_red skewer --output elixir/test/fixtures/printed_costs.json
```
