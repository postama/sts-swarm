# Uppercut

Module: `Spire.Content.BoardGame.Cards.Uppercut`. Rare Ironclad Attack, cost 2.
Hit for 3 damage, then apply 1 Vulnerable (2 upgraded), then 1 Weak. The new
Vulnerable does not amplify Uppercut's own hit. All effects are shared typed
rules in an ordered sequence, preserving status units and target identity.

Python `cards/uppercut.py` supplies these values and ordering. Inspected Java
`cards/BGRed/BGUppercut.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` confirms cost, damage, Vulnerable
upgrade, order, rarity and character. Its Weak Power constructor receives 1,
but its `ApplyPowerAction` amount argument uses the upgraded magic number.
The external action's behavior for an existing Weak stack has not been
independently inspected. The port follows Python's explicit one-Weak rule and
does not claim complete Java stacking parity. Independent printed-card
verification is still required to close this ambiguity.

The basic-card harness records 288 actual Python nonlethal plays across both
variants, Strength 0/2, player Weak 0/1, target Vulnerable 0/1/3, target Block
0/3, existing target Weak 0/1/3 and two seeds. Tests compare exact resources,
status stacks, piles, RNG, previews, state/definition exchange and name
invariance. Rulebook v2.30 p.24 supplies the general caps and status arithmetic.

A full-catalog sequence plays Uppercut then Clash. Tests verify the first
hit's unamplified damage, Vulnerable-before-Weak ordering, the later doubled
Clash hit, and consumption of one Vulnerable while Weak remains for an enemy
Attack. Separate lethal tests cover last-enemy victory and another enemy still
alive: old tokens clear and both later debuffs are skipped or ignored. Raw
Python lethal token values remain in the fixtures beside the official p.13
correction; see [defeated-token behavior](../defeated_tokens.md). These corrected
cases are not raw parity claims. Unported status/Power interactions remain in
the full audit, and passing tests do not establish learned transfer.
