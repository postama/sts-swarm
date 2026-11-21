# Per-use Shiv damage bonuses

Stored and immediate excess Shiv uses can carry an explicit `bonus_damage`
quantity. It defaults to zero and belongs only to that use. The shared token
Attack adds it to base one damage, then uses the existing hit resolver for
Accuracy, other passive modifiers, Strength, stance, Weak, Vulnerable and Block.
It is not written to the token pool or to a duplicate mutable damage resource.

The mechanics tree exposes the typed bonus and its addition inside the actual
token hit body. Target, event-amount and Power-context binding preserve that
quantity. Worker decoding requires a damage unit and exact agreement between
the declared bonus and derived Attack tree. Other uses retain their default
damage unless their own rule supplies a bonus.

Secondary evidence is Python `_use_shiv(..., bonus_damage=...)`, the actual
Shiv surrogate and Accuracy definitions, and pinned `actions/BGUseShivAction.java`
plus `actions/BGUnloadAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. Unload's imported English text
specifies an extra amount for each token used. Fresh printed Unload evidence
remains pending. Shared token Attack and modifier arithmetic retains the
official rule authority described in [Shivs](shivs.md).

`scripts.port_shiv_use_bonus_fixtures` records 96 actual Python uses combining
bonus 0/1/2, Accuracy 0/2, Weak, Vulnerable, Block and Neutral/Wrath with Strength
present. Tests compare HP, Block, status consumption, token/card/Attack counts,
Energy and RNG, with exact previews and worker round trips. Native checks cover
non-persistence, typed binding and malformed worker trees. A composed program
captures the held count, repeats one enemy choice per token and spends each
through the shared lifecycle; it verifies separate facts and no card plays.

This is the shared prerequisite for forced boosted token uses. The named Unload
card, its initial hit and its complete lifecycle need separate catalog evidence.
It does not establish printed-card verification, multiplayer token availability,
copy/replay support or learned transfer.
