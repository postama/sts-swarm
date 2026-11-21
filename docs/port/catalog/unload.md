# Unload

`Spire.Content.BoardGame.Cards.Unload` registers `BGUnload` and `BGUnload+`.
Both are rare Silent Attacks costing one Energy. First deal a two-damage hit
to the selected enemy. Then use all currently held Shivs, choosing a living
enemy separately for each. Those token hits gain one extra damage (two upgraded)
in addition to base token damage, Accuracy and ordinary hit modifiers.

The card composes a normal hit, a snapshot of the owner's token count, repetition,
one enemy choice per iteration and the shared
[per-use Shiv bonus](../shiv_use_bonuses.md). Each token is spent on use and
completes a separate non-card Attack. The physical parent remains in play until
the sequence finishes; its card and Attack facts occur once at completion.
Fresh living targets are offered after every kill. Victory during the initial
hit or any token ends later targeting, completes the parent and clears stored
tokens through the combat scheduler.

Python `cards/unload.py`, imported English localization and pinned
`cards/BGGreen/BGUnload.java`, `actions/BGUnloadAction.java` and
`actions/BGUseShivAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` support the initial hit, snapshot
count, separate targeting, real-token spending and additive per-use bonus.
Independent printed-card verification remains pending. Shared token Attack,
modifier, deferred-ability and terminal rules retain their documented official
authority.

`scripts.port_unload_fixtures` records 256 actual Python plays and every
subsequent chosen token use across both variants, pools 0/1/3/5, Accuracy 0/2,
Weak/Vulnerable 0/2, Block and seeds. Tests compare HP, Block, statuses, Energy,
remaining tokens and RNG at each checkpoint. Python records parent counters
and moves the card earlier; tests retain those raw values and explicitly
subtract the unfinished parent's one card/Attack at pending Elixir checkpoints.
Final counters and piles agree after the choices finish. Thus these comparisons
are not a claim of intermediate parent-lifecycle parity.

Each decision checks exact preview and serialized state. Native tests cover
fresh target sets after kills, four Attack facts versus one card fact for three
tokens plus the parent, initial-hit and token-hit victory, one-time cleanup,
affordability and upgrade/name-invariant definitions. Generic card-play hooks
remain suppressed for token uses as described in the shared correction.
No learned transfer, fresh printed-card verification, multiplayer component
sharing or general potion/copy/replay support is claimed.
