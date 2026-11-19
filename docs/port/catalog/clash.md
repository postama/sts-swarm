# Clash

Module: `Spire.Content.BoardGame.Cards.Clash`. Uncommon Ironclad Attack,
cost 0, hit for 3 damage (4 upgraded). It is playable only when every other
physical hand copy is an Attack. Since Clash itself is an Attack, this matches
the all-Attacks hand restriction. Other copies remain subject to the predicate.

Python `cards/clash.py` and inspected Java `cards/BGRed/BGClash.java` pinned
to `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, damage and upgrade.
Java's inspected `canUse` checks every held card's Attack type and supplies
rarity/character metadata. Independent printed verification remains pending.
The definition uses the shared kind filter and ordinary hit group; no name
dispatch or card-specific legality branch is added.

The shared hand-Attack fixture generator captures 128 actual Python scenarios
for Clash, including both versions, eight hand compositions covering all five
kinds, Energy 0/2, two modifier combinations and enemy Block 0/3. Tests compare
the legal-action mask, rejected execution/preview, exact modified damage,
resources, piles and status consumption. State/definition exchange and
renaming invariance preserve the requirement as well as the body.

A full-catalog Survivor sequence starts with Clash blocked by the Skill in
hand. After Survivor's discard choice and cleanup, Clash becomes legal at zero
Energy and resolves through the same legal-action path. This verifies that
requirements update with public hand movement, rather than being cached from
the initial hand. Source values remain secondary-reference checks; passing
these tests is not evidence of learned transfer.
