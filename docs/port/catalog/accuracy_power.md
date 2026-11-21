# Accuracy Power

Module: `Spire.Content.BoardGame.Powers.Accuracy`, registered key `BGAccuracy`.
Each stack adds one damage to the owner's actual Shiv-token hits, including
immediate overflow uses. Applications add stacks without a reference cap.
It does not add Strength, change ordinary hits or raw damage, or install a
trigger. Removal changes future token hits through live Power state.

Python `powers/accuracy.py` and `_use_shiv`, imported English Accuracy text,
and pinned `powers/BGAccuracyPower.java` plus `actions/BGUseShivAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` support the value and token scope.
The Java use action explicitly excludes potion surrogate attacks from Accuracy.
Independent printed-card verification remains pending. Shared token Attack and
modifier arithmetic follows the official rulebook v2.30, printed pp.17/24.

The definition declares a [scoped passive hit bonus](../shiv_bonuses.md) with
a damage quantity derived from stack count. No interpreter checks its key.
Renaming preserves its mechanics. The registered entity tests rerun the shared
144 Python sequences covering 432 token/ordinary Attack outcomes, rather than
claiming a new independent fixture set. They compare resources, statuses,
token/card/Attack counts, piles and RNG, with preview and worker round trips.
Additional tests cover additive stacks, removal, owner scope and combined
Accuracy/Simmering Fury overflow damage in Wrath.

The [playable Accuracy card](accuracy_card.md) has separate conversion evidence. Potion/copy/replay
interactions, multiplayer component availability and complete run progression
remain separate work. Passing these checks does not establish learned transfer.
