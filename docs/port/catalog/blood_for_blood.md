# Blood for Blood and upgrade

Module: `Spire.Content.BoardGame.Cards.BloodForBlood`.
Uncommon Ironclad Attack. Both variants hit for 4 and initially cost 3 Energy.
After losing HP this combat, base costs a fixed 1 and upgrade a fixed 0.
Repeated losses do not keep discounting; healing does not erase eligibility.
Fully blocked damage does not qualify.

Python `cards/blood_for_blood.py` and pinned Java
`cards/BGRed/BGBloodForBlood.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` provide reference values and
changed-cost behavior. Independent printed base/upgrade verification remains
pending. Copy/replay behavior in the Java implementation is not claimed ported.

The definition reuses the combat HP quantity, shared condition, conditional
Energy expression and ordinary hit group. It requires no new engine behavior.
`scripts.port_hp_cost_fixtures blood_for_blood` records 32 Python histories
across variants, Energy 0/1/2/3 and no loss, blocked damage, healed loss or
repeated healed loss. The shared harness compares actual effective cost,
legality, payment, HP/Block/statuses, piles, exact previews and worker/card
serialization. Display-key changes preserve the mechanics.

Other cost modifiers and independent printed verification remain separate work.
