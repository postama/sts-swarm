# Exhume and upgrade

Module: `Spire.Content.BoardGame.Cards.Exhume`.
Rare Ironclad Skill. Base costs 1 Energy; upgrade costs 0.
Both recover one eligible Exhaust card to hand, if available, then Exhaust.
Both variants carry false recovery eligibility, so this effect cannot recover
other Exhume copies. Eligibility is an explicit trait predicate, not a name check.

## Evidence and limits

Python `cards/exhume.py` supplies the complete typed reference, including
false `recoverable_from_exhaust`. Pinned Java
`cards/BGRed/BGExhume.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` confirms costs, classification,
Exhaust and delegation to `ExhumeAction(false)`. The delegated action's selection
implementation was not independently inspected here. The exclusion is therefore
reported as Python-reference behavior, not independently verified Java or
printed-card behavior. Independent printed base/upgrade checks remain pending.

The general rulebook v2.30 p.12 lifecycle resolves printed text before cleanup.
Elixir keeps Exhume in the playing area until the recovery decision finishes.
Python auto-selects a sole eligible copy and includes multi-copy recovery as a
pending action; Elixir uses the shared continuation for all nonempty eligible
sets. Simple final results agree despite that decision-interface difference.

## Verification

`scripts.port_exhume_fixtures` records 24 actual Python scenarios across both
variants, 0/1/2 eligible cards, excluded Exhume present/absent and Energy 0/1.
Tests compare legal affordability, all eligible selections, ordered hand/Exhaust
piles, Energy, preview prefixes and serialized pending decisions.

A full catalog interaction under Dark Embrace recovers Sentinel, then exhausts
the played Exhume and draws. The older Exhume stays ineligible; recovering
Sentinel emits no new Exhaust event and grants no Sentinel Energy. This verifies
recovery-before-cleanup/trigger order without special-case execution.
Copy/replay behavior, other recovery selectors and authoritative verification
of the Exhume exclusion remain separate work.
