# Distraction Power

`Spire.Content.BoardGame.Powers.Distraction` registers `BGDistractionPower`.
The first actual Weak, Vulnerable or Poison addition to an enemy each turn
queues two Block for the owner. Player recipients and fully capped attempts
do not consume the allowance. The shared Block resolver enforces the player
cap. This composes ordinary token facts, an enemy actor-role filter, a literal
typed Block quantity and a per-turn trigger limit; no engine branch uses the ID.

Python `powers/distraction.py` grants fixed two Block, without scaling by runtime
Power stacks. Reapplication adds stacks but does not reset the shared turn
allowance or increase the gain. The pinned Java `powers/BGDistractionPower.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` stores the constructor amount
separately as `baseAmount`, resets its allowance at turn start and checks Weak,
Vulnerable and Poison applications. Its TODOs leave capped additions, token
types and source credit unresolved. The repository's printed-rule discrepancy
record says tokens must actually be placed; Elixir preserves that interpretation.
Fresh printed-card verification and stacked-copy interpretation remain pending.

The existing `scripts.port_enemy_debuff_trigger_fixtures` supplies 12 actual
Python sequences and 60 resource checkpoints for this named Power, including
player debuffs, repeated applications, token caps and corrected player Block
caps. Native checks cover reapplication, turn reset, queued removal, previews,
serialization and mechanics invariant to renaming. Triggered Block stays deferred
until the printed effect program completes through the shared reaction scheduler.

The [playable card](distraction_card.md) has separate lifecycle evidence. Source-player credit is not part of
token events yet; this definition is supported for solo applications, not a
claim of multiplayer attribution. Corpse Explosion and Heart Invulnerable tokens
remain unsupported. Correctness tests do not demonstrate learned transfer.
