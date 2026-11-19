# Battle Trance

Module: `Spire.Content.BoardGame.Cards.BattleTrance`. Uncommon Ironclad Skill,
cost 0. Draw 3 cards (4 upgraded), then prevent ordinary draws for the remainder
of the player turn. The next player-turn reset clears the restriction before
opening draws. The card finishes in discard. Its definition composes ordinary
draw, explicit draw control and shared cleanup; no card-name branch is used.

Python `cards/battle_trance.py`, the inspected `PREVENT_DRAW` branch and
`_start_turn` reset establish the restriction lifecycle. Pinned Java
`cards/BGRed/BGBattleTrance.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` confirms cost, counts, order,
upgrade, rarity and character, and delegates the restriction to external
`NoDrawPower`. That implementation has not been independently inspected.
Printed-card verification and other status interactions remain required audit
work. Rulebook v2.30 p.12/p.18 supports printed-program-before-trigger timing.

`scripts.port_battle_trance_fixtures` records 48 actual Python plays across both
variants, draw supply 0/2/6, discard supply 0/2, initially blocked/unblocked draw
and two RNG seeds. It preserves the immediate result before attempting another
draw through the shared Python resolver. Tests compare exact piles, Energy,
restriction state and RNG; every later attempt is blocked. Previews stop before
unknown printed draws without prematurely installing the later restriction,
and blocked/empty-supply cases provide exact consequences. State/definition
exchange and renaming invariance are also checked.

Further tests exercise three interaction boundaries:

- Abilities queued by the printed draws resolve after the restriction, so their
  extra draw attempts draw zero and consume no RNG.
- With Dark Embrace in play, Warcry's printed draw is blocked, its direct
  topdeck choice still works, and its later Exhaust draw is also blocked. The
  selected known top remains known and undrawn.
- A real combat discards the remaining hand and advances through the enemy
  turn. The restriction clears before the next opening draw, which takes the
  actual top card from the setup-shuffled deck.

These interaction tests verify the shared Elixir timing and information
boundaries; they do not claim complete Python callback/turn replay parity,
independent printed validation or learned transfer.
