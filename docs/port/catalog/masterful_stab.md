# Masterful Stab and upgrade

Module: `Spire.Content.BoardGame.Cards.MasterfulStab`.
Uncommon Silent Attack. Base hits for 2; upgrade for 3.
Both initially cost 0. After the owner loses HP this combat, base costs a
fixed 2 Energy and upgrade a fixed 1. Repeated losses do not keep increasing
the cost; healing does not return it to zero. Blocked damage does not qualify.

The definition composes a condition over typed combat HP history with two
Energy quantities, then uses the ordinary hit group. No permanent per-card
mutation or card-name cost handler is needed.

Python `cards/masterful_stab.py` records this intended fixed-price rule.
Pinned Java `cards/BGGreen/BGMasterfulStab.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` confirms initial cost, damage,
upgrade and changed-cost values, but has a TODO about whether the changed cost
stops at the intended cap. Elixir follows Python's explicit conditional rule.
Independent printed base/upgrade verification remains pending; the Python
source's printed-rule attribution is not treated as an independent check here.

`scripts.port_hp_cost_fixtures masterful_stab` records 32 actual Python
histories across variants, Energy 0/1/2/3 and no loss, fully blocked damage,
one healed HP loss or repeated healed HP losses. Tests compare the effective
cost, legal actions, payment, damage/status resources, piles, HP history,
exact previews and serialized card/state. Renaming preserves mechanics.

Other cost modifiers, copies/replays and independent printed verification
remain separate work.
