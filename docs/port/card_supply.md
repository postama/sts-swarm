# Card acquisition from the Daze supply

`CardSupply` moves existing physical supply copies to a player's draw top.
**User clarification:** take as many Dazes as remain, ignore the shortfall, and
continue resolving the card. A request for two with one available gains one;
with none available it gains none. A shortage does not prevent playing the
parent or cancel its other effects.

The official reprint rulebook v2.30 lists ten Daze cards on p.3, sets up their
separate unshuffled deck on p.4, and describes draw-top acquisition and return
on Exhaust on p.24. The p.18 shortage FAQ explicitly discusses tokens rather
than the Daze deck. The shortage policy above records the user's clarification;
it is not represented as a newly found published FAQ.

Python's `ADD_TO_DRAW_TOP` creates the requested number of definition keys
without checking a supply. Native acquisition instead selects structurally
matching existing physical copies across players' public supply zones, up to
the requested count. It preserves known draw positions/contents and ordinary
card-movement facts. Exhausted copies return to their holder's supply and are
available to every player again. There is no instance allocation, RNG use,
card-play fact or Draw event from the acquisition itself. Template identity does
not select behavior; a renamed equivalent definition matches.

A complete board-game checkpoint should account for the ten physical Dazes
across supply and player zones. The rule does not create or replenish missing
copies. Its public result exposes requested, gained and shortfall quantities,
all typed as counts. Previews and worker execution use the same partial-gain
policy. Codec remains on the single fixed development schema version 1.

## Verification

The shared `scripts.port_card_move_fixtures` generator's `--supply-cards` mode
runs 64 actual source transitions for requests zero/one/two/ten, availability
zero/one/two/ten, existing/empty draw piles and two seeds. Raw unlimited Python
draw piles remain beside corrected actual source transitions whose acquisition
count is limited to availability. Native checks compare physical definitions,
counts, known top, RNG, exact previews and worker exchange. Additional coverage
checks global player access, repeated Exhaust/reuse without allocation, template
renaming and later printed effects after empty or partial acquisition.

Both variants of Wild Strike, Power Through and Immolate use the shared rule.
Their existing 288 named source plays cover hit/Block modifiers, caps, row and
Boss targets and immediate-victory correction. Native shortage cases account
for unavailable Dazes in another player's discard pile and verify that all six
definitions remain playable, resolve their hit/Block and payment, acquire only
available copies and finish physical cleanup. A Double Tap copy consuming the
last Daze does not prevent the original's hit or cleanup. Snecko Eye's standalone
gain-Daze option uses the same policy without adding a Relic lifecycle.

Python can acquire Dazes after lethal damage, and its pending row-hit path can
acquire them before the chosen hit resolves. Native text order resolves the hit
first and stops later effects on immediate victory. The named source fixtures
retain those raw draw piles beside the correction.

```sh
python -m scripts.port_card_move_fixtures --supply-cards dazed --output elixir/test/fixtures/card_supply.json
python -m scripts.port_card_move_fixtures --gain-cards wild_strike power_through immolate --output elixir/test/fixtures/daze_cards.json
```

Sources: [official rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf),
Python card definitions/`ADD_TO_DRAW_TOP`, imported English text,
`known_gameplay_gaps.json` and the user clarification above. No Java source was
consulted.
