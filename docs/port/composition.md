# Ordered composition, conditions, and repetition

`Spire.Program` interprets typed effect sequences, conditionals and repetitions.
Every atomic operation uses `Resolver.resolve/2`; its ordered consequence trace
is also used for previews. Quantity reads evaluate at each operation; repetition
counts snapshot once on entry. Conditions compare quantities of the same unit
and compose with all/any/not. Mechanic trees preserve nesting, both conditional
branches, repetitions, order, numerical quantities and units.

Official rulebook v2.30 p.12 specifies top-to-bottom resolution, and p.14
describes multiple distinct hits. Python `_resolve_effect_sequence` and repeated
damage branches are implementation references. Tests cover order-sensitive
Block-scaled damage, state-dependent conditions, entry-snapshot repetition,
per-operation resource reads and ordered hit consequences. Conditional tests
are synthetic mechanics checks, not verified card conversions.

This layer does not yet model triggered reactions, legal actions, combat phases,
terminal-state interruption, hit-modifier snapshots, target choice or chance.
It must be wrapped by those engine rules before serving as a playable combat
action interpreter. There are no arbitrary callbacks or entity-name dispatch.
The exposed resource state is currently entirely public, so deterministic
preview adds no hidden information. Hidden draws must not later reuse exact
preview without a chance-aware boundary.
