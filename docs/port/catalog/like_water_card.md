# Like Water card

Module: `Spire.Content.BoardGame.Cards.LikeWater`. Uncommon Watcher Power,
cost 1 for both variants. Apply one Like Water stack (two upgraded), then put
the physical card in the Power area. It grants no immediate Block. The shared
[Power](like_water_power.md) handles later Calm-eligible end-turn events.

Python `cards/like_water.py` and inspected pinned `BGPurple/BGLikeWater.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, stack counts,
upgrade and metadata. Independent printed-card verification remains pending.
Shared Power placement, end-turn ability ordering, stance behavior and Block
cap follow rulebook v2.30 pp.6/12/17/24. The 999-stack bound and captured Calm
eligibility retain the reference/evidence limits described with the Power;
they are not new printed-rule verification claims.

16 actual Python plays compare costs, resources, persistent placement and RNG
through the standard catalog verifier. Direct checks verify one/two-stack
applications with no immediate Block or queued ability. Full combat tests play
Tranquility or Crescendo to establish Calm or Wrath and run two complete turns,
alongside Neutral cases. Only Calm produces one/two Block before the enemy's
three-damage hit. Wrath instead adds its ordinary end-turn damage. Tests verify
HP loss, Block/energy reset, persistent stance, physical Power placement and
stack state. Previews agree on known protection/damage and pause at the next
unknown shared die roll rather than revealing its result.

A further test plays another physical copy at the reference maximum: it still
pays its Energy and enters the Power area, but the actual stack change is zero.
The requested versus actual quantities use the shared capped resolver.
Serialized states and queued combat checkpoints round-trip, and the standard
verifier checks renaming invariance. No new simulator grammar is needed.
Other Power modifiers, copy/replay, multiplayer and end-of-combat cleanup remain
outside this coverage; no learned transfer is claimed.
