# Enemy row state and the shared Boss

Authority: official rulebook v2.30 p.14 explicitly includes the Boss, if present,
in player effects targeting all enemies in a row. Page 13 confirms that defeated
enemies are dead and that enemy action order depends on rows, with Bosses last.
This change establishes row state and membership, not the later action-order
or multiplayer targeting behavior.

`EnemyLayout` stores exactly one nonnegative integer row for every enemy actor,
including defeated enemies, and an optional Boss actor ID. The default is row 0
for all enemies with no Boss designation, preserving existing solo fixtures.
The Boss's assigned row remains explicit encounter metadata; row membership
includes a living Boss regardless of that assignment, once only. Defeated
enemies are excluded from affected members but keep their location metadata.
Rows are membership/order labels, not damage or resource quantities. Names and
card definitions do not determine membership or Boss status.

`EnemyLayout.members/2` derives the sorted living members of a row from this
state. It permits queries about empty rows, which can still include the Boss;
this is a membership query, not a claim that choosing every empty row is a
legal action. Row updates and Boss designation are immutable encounter-state
operations, not effect resolutions: they consume no RNG and emit no reaction
facts. No actor movement mechanic or summons are implemented by these setters.

The public observation includes row and Boss metadata. Trusted state schema 28
introduced it; current schema 31 also supports [area effects](enemy_areas.md)
and [chosen enemy decisions](enemy_choices.md).
The decoder rejects older states, missing enemy assignments, player or
unknown actors in the layout, invalid row values and invalid Boss designations.
Combat schema 4 contains the explicitly versioned state envelope and requires
the nested state to use the current state schema; its own payload fields are unchanged.
Combat validation also checks the layout. Rule/card grammars are unchanged.

Tests cover row-plus-Boss membership, defeated actors, removing the Boss
designation, row-zero defaults, strict serialization, public visibility,
independent Task simulations, canonical ordering and unchanged RNG/resources.
The Python reference stores `EnemyMember.row`, `enemy_row`, and
`boss_enemy_index`; its row targeting includes the shared Boss. This change
does not claim full action/replay parity with that targeting implementation.
Shared row effects are implemented separately in [area execution](enemy_areas.md).
Conditional target decisions are implemented in [enemy choices](enemy_choices.md).
Encounter setup, enemy turn
ordering, summons and multiplayer player-row state remain required work in
the original port scope. No model training or learned transfer is claimed.
