# Demon Form Power

Module: `Spire.Content.BoardGame.Powers.DemonForm`. At the start of the owner's
Player Turn, gain 1 Strength per stack, up to the ordinary maximum of 8. Both
stacks and gained Strength persist across turns. The definition composes an
owner-scoped turn-start trigger and the shared Strength resolver.

Python `GAIN_DEMON_FORM` and `_start_turn`, and imported English
`BoardGame:BGDemonForm` localization at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`, supply secondary evidence.
Inspected `BGRed/BGDemonForm.java` applies one point of external `DemonFormPower`;
that external implementation was not inspected. Independent printed-card
verification remains pending.

Official rulebook v2.30 p.12 places start-of-turn abilities after reset, draw
and die roll; p.24 caps ordinary Strength at 8. Python grants its dedicated
Demon Form resource before the opening draw. Elixir intentionally uses the
shared later start window. A synthetic draw-triggered card that grants Block
equal to current Strength verifies this difference: the opening draw sees old
Strength, then Demon Form increases it after the die is locked. The synthetic
card isolates timing and is not another catalog entry.

12 actual Python sequences compare Strength, Energy and stack persistence
over three rounds, spanning stacks 1/2/3 and initial Strength 0/6/7/8. These
resource comparisons do not assert draw timing, RNG or full combat parity.
Further tests cover the official timing correction, owner scope, actual capped
gain, preview consistency and serialized pending combat reactions. Mechanics
remain invariant under renaming. End-of-combat cleanup and unported modifiers
remain outside these checks; tests are not evidence of learned transfer.
