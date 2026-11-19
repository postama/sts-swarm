# Offering

Module: `Spire.Content.BoardGame.Cards.Offering`. Rare Ironclad Skill, cost 0.
Lose 1 HP, gain 2 Energy, draw 3 cards (5 upgraded), then Exhaust. Direct HP loss
bypasses Block and records actual combat HP-loss history. Energy uses the shared
cap of 6. Each step is an ordinary shared effect in an ordered sequence.

Sources are Python `cards/offering.py` and inspected Java
`cards/BGRed/BGOffering.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. They agree on values, ordering,
Exhaust and upgrade; Java confirms character and rarity. Independent printed
card verification remains pending. Rulebook v2.30 p.24 confirms direct HP loss
versus Block and the Energy cap.

`scripts.port_offering_fixtures` records 192 nonlethal Python plays across
variants, HP 2/10, Energy 0/5/6, Block 0/4, zero/four draw cards, blocked/unblocked
draws and two RNG seeds. Tests compare exact HP, Block, Energy, piles, RNG and
one HP of combat history, with serialized states/definitions, exact blocked-draw
previews and appropriate chance boundaries for hidden draws.

The fixture also retains a lethal Python result: starting at 1 HP, Offering
reduces HP to zero but still gains Energy and draws. Elixir follows immediate
defeat (rulebook p.13), stopping those printed steps while retaining the normal
played-card cleanup. A focused test checks unchanged Block and Energy, untouched
draw/discard piles, Exhaust cleanup and an exact deterministic preview. This is
an explicit intentional correction, not raw replay parity.

A full-catalog sequence with Dark Embrace verifies that Offering completes its
printed draws before its Exhaust-triggered draw. Its HP loss enables Blood for
Blood+'s shared history-based cost discount, allowing the previously unaffordable
card to be played without spending the new Energy. Both Offering variants are
covered. Trigger timing follows rulebook p.12/p.18; these interactions are
Elixir behavior checks rather than Python interaction-parity claims. Renaming
preserves mechanics; no learning claim is made.
