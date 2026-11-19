# Fiend Fire

Module: `Spire.Content.BoardGame.Cards.FiendFire`. Rare Ironclad Attack, cost 2.
Capture the remaining hand size, Exhaust the whole hand, then hit one target
that many times for 1 damage per hit (2 upgraded). Finally Exhaust the played
card. The count excludes the card being played and cannot grow when Exhaust
abilities later draw cards.

Sources are Python `cards/fiend_fire.py`, Java `cards/BGRed/BGFiendFire.java`
and its inspected `actions/BGFiendFireAction.java`, pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. Java captures the hand size,
queues every physical hand copy for Exhaust before its hit actions, and
confirms cost, per-hit damage, upgrade, rarity and character. Independent
printed-card verification remains pending.

Rulebook v2.30 p.14 confirms that per-count attacks form one multi-hit group:
Strength and Weak/Vulnerable affect every hit equally, the target remains the
same, and one token is removed after the complete group. The Elixir definition
combines shared quantity snapshots, simultaneous transfers and grouped hits.
It has no Fiend Fire-specific arithmetic or dispatch.

`scripts.port_fiend_fire_fixtures` records 96 actual Python plays: both
variants, zero/one/three held cards, Strength 0/2, Weak and Vulnerable absent
or present, and enemy Block 0/3. Tests compare exact damage, status consumption,
Energy, physical hand/discard/Exhaust piles and exhausted-copy counts. Empty
hands perform zero hits while retaining the existing declared-Attack token
semantics documented in the hit-group port. Exact previews, worker state and
definition exchange, and renaming invariance are verified.

Additional tests verify that a lethal first hit still follows the whole-hand
Exhaust, skips the remaining hits, and cleans up Fiend Fire into Exhaust.
A full-catalog Sentinel/Dark Embrace interaction verifies that the captured hit
group completes before the queued Energy and draw abilities. The hand Exhausts
share one occurrence window; Fiend Fire's cleanup Exhaust creates a later
window. Rulebook p.12/p.18 supports printed-program-before-trigger timing.
This interaction is an Elixir behavior check, not a Python interaction-parity
claim. Source-specific values and broader multiplayer behavior still require
the final catalog audit.
