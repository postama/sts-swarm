# Metallicize Power

Module: `Spire.Content.BoardGame.Powers.Metallicize`. At the end of the owning
Player Turn, gain 1 Block per stack. The ordinary Block resolver applies the
maximum of 20. Stacks persist across turns; gained Block is reset to zero at
the next Player Turn's reset step. The ability does not trigger at Enemy Turn end.

Python `GAIN_METALLICIZE` and end-turn functions, and imported English
`BoardGame:BGMetallicize` localization at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`, supply the secondary behavior
evidence. Inspected `BGRed/BGMetallicize.java` applies one point via external
`MetallicizePower`; that external implementation was not inspected. Independent
printed-card checks remain pending. Official rulebook v2.30 p.12 explicitly
allows end-turn abilities in player-chosen order before discard and resets
Block at next turn start; p.24 supplies the cap.

This implementation composes a stacked owner-scoped turn-end trigger and
ordinary Block gain. It uses the existing reaction window, including selectable
ordering with hand abilities, rather than hard-coding a Metallicize phase.
Python's dedicated before/after-hand switch is not copied into the rule vocabulary.

Nine actual Python EndTurn sequences compare HP, Block reset, Energy and
persistence over two rounds against a fixed 3-damage enemy. They do not compare
full state, RNG, die outcomes or all legal actions. Further Elixir tests verify
selectable order against a Block-removing hand ability, Enemy Turn exclusion,
actual capped gain, combat-state exchange and preview equality. The ordering
test uses a synthetic hand ability to isolate the shared timing rule; it is not
a claim of catalog coverage for another card. End-of-combat cleanup and unported
modifiers remain outside coverage; tests do not show learned transfer.
