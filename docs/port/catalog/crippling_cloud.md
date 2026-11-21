# Crippling Cloud

`Spire.Content.BoardGame.Cards.CripplingCloud` registers `BGCripplingCloud` and
`BGCripplingCloud+`, uncommon Silent Skills costing two energy and Exhausting.
Choose one occupied row. Apply one Poison per living member, including the Boss
once, then one Weak to the same row. The upgrade increases Poison to two without
changing cost, Weak or Exhaust. The single scoped choice composes two ordinary
area resource effects; no card-specific resolver or model token is needed.

Python `cards/crippling_cloud.py` explicitly reuses the row for both effects.
The repository's printed-rule discrepancy record supports that interpretation.
Pinned `cards/BGGreen/BGCripplingCloud.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` supports costs, quantities, upgrade
and Exhaust but applies both tokens to every enemy. Elixir preserves the recorded
printed chosen-row correction, with the official shared area/Boss rules. Fresh
printed-card verification remains pending.

`scripts.port_crippling_cloud_fixtures` executes 64 actual Python scenarios and
all 96 affordable row outcomes, covering both versions, dead members, initially
capped Weak, existing Poison, seeds and insufficient energy. Comparisons cover
per-member HP/Weak/Poison, energy, zones and RNG. Elixir keeps the copy in playing
until selection completes, then records one Skill and card play and Exhausts it.
These final-state comparisons do not claim Python's intermediate card-count
timing is identical. Pending choices round-trip through worker serialization;
deterministic previews equal execution, and renaming preserves mechanics.

Native cap interactions check 29/30 shared Poison with zero/three Weak. Under
scarcity the selected row enters the user-selected [random priority convention](../area_poison.md),
then Weak still resolves against the same row and the card Exhausts. Previews
stop before sampling with the copy still playing. At full Poison, Weak remains
eligible to trigger Distraction; when both tokens are capped it does not.
Feel No Pain and Distraction resolve only after the card finishes, preserving
their separate causal event windows. Source-player credit, additional token
types and multiplayer/run lifecycle limits remain those of the shared mechanics.
