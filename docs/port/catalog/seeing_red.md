# Seeing Red

Module: `Spire.Content.BoardGame.Cards.SeeingRed`. Common Ironclad Skill,
cost 1 (0 upgraded). Gain 2 Energy, then Exhaust. Costs are paid before the
reward; a base card in a zero-Energy hand is unplayable despite its eventual
net gain. The upgrade is playable at zero Energy. The shared Energy cap is 6.

Sources are Python `cards/seeing_red.py` and inspected Java
`cards/BGRed/BGSeeingRed.java` pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. They confirm cost, reward,
Exhaust and cost-only upgrade; Java confirms character and rarity. Independent
printed-card verification remains pending. Rulebook v2.30 p.12 supports the
pay-before-printed-effects lifecycle, and p.24 confirms the Energy cap.

`scripts.port_seeing_red_fixtures` records eight actual Python scenarios across
variants and Energy 0/1/5/6. Tests compare legal play, payment and reward order,
final Energy, physical zones, exact previews and state/definition exchange.
The unplayable case rejects execution. Renaming preserves mechanics.

A full-catalog sequence plays Dark Embrace, leaving zero Energy, then the free
Seeing Red upgrade. It verifies that the 2 Energy and Exhaust cleanup finish
before the queued Dark Embrace draw. The known top card produces exact
consequences without leaking hidden data. This is an Elixir timing check under
the shared p.12/p.18 rules, not a Python interaction-parity or learning claim.
