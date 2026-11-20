# Mental Fortress card

Module: `Spire.Content.BoardGame.Cards.MentalFortress`. Uncommon Watcher Power,
cost 1 for both variants. Apply one Mental Fortress stack (two upgraded), then
place the physical copy in the Power area. There is no immediate Block grant;
the shared [Power](mental_fortress_power.md) reacts to later stance changes.

Python `cards/mental_fortress.py`, imported English localization and inspected
pinned `BGPurple/BGMentalFortress.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, stacks, upgrade and
metadata. Java delegates behavior to external `MentalFortressPower`, which was
not inspected. Independent printed-card verification remains pending. Shared
Power placement, deferred timing, stance behavior and Block cap follow official
rulebook v2.30 pp.6/12/17/24.

16 actual Python plays compare payment, persistent physical placement,
resources and RNG through the standard catalog verifier. Additional checks
verify exact one/two-stack application at one Energy with no immediate Block
or triggered ability. A full combat test plays both variants as separate
physical Powers, then Tranquility and Eruption. Each stance change grants
three Block after printed text. Body Slam then reads six Block as damage,
and Wrath adds one through the ordinary hit resolver. At end of turn, that
Block absorbs Wrath's one damage before the enemy's six-damage hit, leaving
one actual HP loss. The physical Powers persist across the turn boundary.

Previews and serialized pending reactions agree with execution, and the
standard verifier checks definition exchange and renaming invariance. No
simulator grammar changes are needed. Copy/replay, passive modifiers and
end-of-combat cleanup remain outside this coverage; no learned transfer is claimed.
