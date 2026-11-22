# Defeated enemies and tokens

Rulebook v2.30 p.13 states that an enemy reduced to zero HP dies and loses its
tokens. The shared HP transition now clears the currently implemented Block,
Strength, Weak and Vulnerable resources on a newly defeated enemy, for both
ordinary damage and direct HP loss. Later status or Block gains cannot put
new tokens on that defeated target, including when another living enemy keeps
combat ongoing. Removal operations remain harmless and available for hit-group
cleanup.

Consequences distinguish damage absorption from defeat cleanup. For example,
direct HP loss can kill an enemy holding 5 Block: `block_consumed` remains zero
and `tokens_cleared.block` reports 5. Ordinary lethal damage consumes Block
before HP and separately reports the remaining status tokens cleared. Ignored
gains expose `ignored_defeated_target`; no positive gain/debuff event is emitted.
The same resolver supplies execution and previews.

This is an intentional Python-reference correction. Body Slam's lethal fixture
rows preserve raw Python Vulnerable beside the corrected zero-token result,
with an explicit classification. Nonlethal rows remain ordinary parity checks.
Tests cover both HP paths, direct-loss Block accounting, living capped targets,
dead-target gains/debuffs, positive-event suppression, multi-enemy continuation,
and exact consequences. Existing catalog tests verify the correction through
normal card plays and worker exchange.

The helper must be extended when additional token resources are ported. Enemy
Power/on-death/summon lifecycle and end-of-combat cleanup remain required shared
work; this change does not claim those unported systems are complete. It does
not change the frozen Python scope or provide evidence of learned mechanics.

## Threshold defeat and defeat facts

`Effect.defeat_if_hp_at_most` compares a living enemy's current HP with a typed
HP threshold, then sets eligible HP to zero. Judgment's imported text explicitly
says to set HP to zero; this is neither damage nor an HP-loss operation. Block
is not consumed, and HP-loss, damage, hit and Block-break abilities do not fire.
The consequence exposes the threshold, HP removed and separately cleared tokens.
Newly defeated enemies release Poison to the shared pool just as with other
defeat paths. Dead targets do not create a second defeat.

All three paths publish the shared `actor_defeated` count fact once, including
ordinary damage and direct HP loss. This supplies future death callbacks
without making this change implement enemy-specific death/revival systems.
The parameterized `threshold_defeat_fixtures` generator in
`scripts/port_combat_hp_fixtures.py` exercises 112 actual Python resolver cases;
raw Python tokens are retained beside the official p.13 cleanup correction.
Native tests also check Poison release and absence of damage-related callbacks.
