# Poison tokens and end-turn HP loss

The [official rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf),
printed pages 12 and 17, establishes the shared end-turn ability window and
Poison's rules: one HP lost per token, ignoring Block, no normal token decay,
and at most thirty tokens combined on all enemies. Tokens leave an enemy on
defeat. The inspected PDF has SHA-256
`50bfb512dc1ac982a483ea1d2e61bb5ba856d96f73636b47e4372d0fe5d587a9`.

`Effect.apply_poison` accepts a typed Poison quantity and a concrete or bound
enemy target. Applications use remaining capacity across the entire current
pool. Zero applications and full-pool attempts add nothing; dead enemies ignore
applications. Positive actual additions emit the shared debuff-applied fact.
The public sparse pool stores positive counts only. A typed `poison` resource
read returns zero when an enemy has none; it can be explicitly converted to HP
or combined with other numerical expressions.

One derived shared end-turn ability exists while any Poison is present. It
participates in the same selectable window as other end-turn abilities, before
hand discard. Its `Poison.proc` rule reads current counts when resolved and
passes HP-loss effects through the ordinary batch resolver, with one deferred
HP-loss event window after the batch. It does not create hit or damage-loss
facts. Surviving enemies keep their tokens. Defeats clear their pool entries,
free capacity and remove the derived ability when no Poison remains. Damage
and direct HP-loss consequences report Poison removed on defeat.

Public observations expose the pool and shared rules: typed thirty-token
capacity, all-enemy scope, one HP per token, Block bypass and no consumption.
The same definitions and execution path produce action previews. Worker state
contains the pool and derived ability, and decoding checks their agreement,
enemy eligibility and total capacity. There is no identity-based dispatch on
the Python Poison or proccer Power keys.

## Reference comparisons and limits

For [area applications](area_poison.md), the user selected a simulator convention
for scarce tokens: allocate left-to-right when physical positions exist,
otherwise randomly with the controlled RNG. Current enemy layout records rows
and a Boss, not left-to-right positions. This is a user-selected convention,
not an official clarification. The implementation shuffles target priority when
the remaining supply is positive but insufficient, then fills each requested
amount in that order. Deterministic previews stop before that random allocation.

`scripts.port_poison_fixtures` executes Python's `APPLY_POISON` and actual
`END_TURN_BEFORE_CARDS` Poison-proccer callbacks. Its 72 scenarios vary three
application amounts and seeds across three enemies, checking applications and
two subsequent callbacks. Tests compare each enemy's HP, Block and token count,
plus RNG, exact previews and state exchange. They establish callback resource
parity, not complete Python end-turn or reactive-ability parity.

Pinned secondary sources at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` are `powers/BGPoisonPower.java` and
`powers/BGPoisonProccerPower.java`. The proccer iterates poisoned enemies during
the player end-turn ability boundary. The Poison source contains physical-pool
TODO comments; official global capacity is authoritative here. Python's
`powers/poison.py` declares the shared pool and its resolver enforces it.

Native coverage checks death freeing capacity, ignored defeated targets,
separate HP-loss facts, Block and Vulnerable remaining unchanged on nonlethal
Poison, player-chosen ordering before/after a Poison-adding end ability,
lethal resolution before discard and enemy attacks, batch HP-loss facts,
typed resource reads and malformed worker-state rejection. Tests also confirm
that the global rule's fixed Block-bypass semantics cannot be substituted in
serialized inputs.

[Deadly Poison](catalog/deadly_poison.md) has separate named-card and lifecycle
evidence. [Poisoned Stab](catalog/poisoned_stab.md) covers a preceding ordinary
hit, defeated-target handling and Exhaust timing. Other Poison-producing cards
and Powers remain separate conversions. [Catalyst](catalog/catalyst.md) composes
live Poison reads with scaled applications to multiply tokens under the cap.
[Bane](catalog/bane.md) reads the selected target's live count for conditional
ordinary damage without consuming tokens. The single-target
[Noxious Fumes Power](catalog/noxious_fumes_power.md) adds Poison through an
ordered start-window ability and a fresh enemy choice. Area
application now uses the explicit [scarce allocation convention](area_poison.md).
Poison transfer, incoming HP-loss
prevention, instant death responses, multi-phase enemies and complete
multiplayer/run lifecycles need their own behavior ports and source checks.
These correctness checks are not evidence of learned transfer or full-port
completion.
