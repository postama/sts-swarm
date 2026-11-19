# Pommel Strike and upgrade

Module: `Spire.Content.BoardGame.Cards.PommelStrike`.
Common Ironclad Attack, cost 1. Both variants hit for 2 damage, then the base
draws 1 card and the upgrade draws 2. The upgrade changes draw count, not damage.
Contains-Strike metadata is explicit rather than inferred from the name.

Python `cards/pommel_strike.py` and pinned Java
`cards/BGRed/BGPommelStrike.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` establish reference values,
order and metadata. Independent printed base/upgrade verification remains pending.

`scripts.port_basic_card_fixtures pommel_strike` records 96 actual Python
plays across variants, hit modifiers, Block and two RNG seeds. Tests compare
resources, ordered piles and exact RNG through the upgraded draw's reshuffle,
keeping the playing card outside the discard pile. Previews expose the hit's
deterministic consequences before stopping at the unknown draw. Rules remain
typed and survive serialization and display-key changes.

Focused tests verify that killing the last enemy prevents the following draw,
per official rulebook v2.30 p.13 immediate combat end, and that a blocked draw
does not expose hidden cards. Other on-death/replacement exceptions, copy/replay
mechanics and broader modifiers remain separate ports.
