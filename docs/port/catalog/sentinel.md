# Sentinel

Elixir module: `Spire.Content.BoardGame.Cards.Sentinel`.
Base/upgraded keys are `BGSentinel` and `BGSentinel+`.
Cost 1, Skill, uncommon Ironclad. Base grants 2 Block on play and 2 Energy
when this copy is exhausted. Upgrade grants 3 Block and 3 Exhaust Energy.
Playing the card ordinarily discards it; the Exhaust ability does not fire
merely because it was played.

## Provenance and limits

Secondary source: LuaViper's `cards/BGRed/BGSentinel.java`, pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`.
Its constructor, `use`, `triggerOnExhaust` and `upgrade` establish the
reference values and callback. The Python reference is
`spire_rl/game/content/board_game/cards/sentinel.py`.

The Python source and known-gameplay-gaps record describe printed Block
targeting as any player; the Java implementation targets self and marks the
any-player behavior as TODO. Elixir currently supports solo combat and grants
Block to the sole player. Choosing a multiplayer Block recipient is unported.
The Exhaust Energy goes to the acting player. No independent check of the
base or upgraded printed card was completed for this port; Python/Java
agreement is reference parity, not authoritative printed-card verification.

## Verification

`scripts.port_sentinel_fixtures` records 20 actual Python catalog cases across
base/upgrade, play/Exhaust, and starting Energy 0/1/3/5/6. Tests compare Block,
Energy (including its cap), ordered hand/discard/Exhaust zones and affordability.
They verify that ordinary play does not trigger the Exhaust ability, that
Exhaust queues exactly this copy's intrinsic ability, and that exact previews
agree with execution. Serialization and renaming preserve structured mechanics.
The ability reuses shared typed Energy gain and copy-filtered triggers.
