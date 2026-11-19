# Dark Embrace card and upgrade

Module: `Spire.Content.BoardGame.Cards.DarkEmbrace`.
Keys: `BGDark Embrace` and `BGDark Embrace+`.
Uncommon Ironclad Power. The base costs 2 Energy; the upgrade costs 1.
Both apply one stack of the same structured Dark Embrace Power, then use
ordinary Power-card cleanup. Multiple played copies remain distinct physical
cards but combine into one Power instance's numeric stack count.

## Evidence and limits

Cost, upgrade, classification and application follow Python
`cards/dark_embrace.py` and pinned Java
`cards/BGRed/BGDarkEmbrace.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`.
Independent printed card/upgrade image checks remain pending.
The [Power evidence](dark_embrace_power.md) distinguishes the official
rulebook v2.30 p.18 Exhaust/Ethereal interaction from secondary stack/guard
references. Source agreement is not reported as a printed-card audit.

`scripts.port_dark_embrace_card_fixtures` records four actual Python play
sequences: base/upgrade and one/two copies, followed by Exhaust. Tests compare
Energy payment, physical Power-card count, combined stack count and ordered
draw results. Previews and worker/catalog round trips preserve the rules.

A separate full Elixir combat test plays the base and upgrade, exhausts an
Ethereal card at end turn, draws two cards through the resulting actual Power
instance, and verifies that those cards' Ethereal/end-turn HP-loss text is
ignored and they survive discard without gaining Retain memory. It also
serializes the pending Exhaust-draw checkpoint and checks the hidden-preview
boundary. This exercises the official FAQ interaction beyond a synthetic hook.

Power-card replay/copy mechanics, multiplayer, global end-of-combat cleanup and
other ongoing Powers' modifiers remain separate work.
