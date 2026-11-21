# Weave

`Spire.Content.BoardGame.Cards.Weave` defines cost-0 Watcher uncommon Attacks:
one ordinary hit of damage 1, or 2 upgraded. When selected for Scry discard,
instead play that physical copy for free with an additional 5 damage, or 6
upgraded. The resulting Scry hits are 6 / 8 before ordinary modifiers. The
definition preserves the base and added amounts as a typed addition inside
the per-play body; it does not replace them with an identity-based operation.

The immediate rule uses `Autoplay` from the Scry holding zone. It checks the
shared card-play restrictions before choosing a target or entering playing.
With multiple living enemies, each copy gets its own fresh target choice;
with one survivor, it targets that survivor directly. It finishes before the
next selected copy or the originating card's continuation. Successful play
replaces discard, so no false Scry-discard fact is emitted. If play is blocked,
the physical copy falls back to actual discard. No Scry bonus persists into
later plays or mutates the catalog definition.

## Sources and verification

Python `cards/weave.py`, imported localization and inspected pinned
`cards/BGPurple/BGWeave.java` plus
`actions/BGPlayCardFromDiscardPileAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` support the normal damage, added
amounts, replacement play and target selection. Java's comment leaves no-play
interactions unresolved. The repository's `known_gameplay_gaps.json` records
that Python honors the printed no-more-cards restriction; Elixir shares that
generic block rather than reproducing an unverified mod outcome. Fresh
independent printed-card inspection remains pending. Shared Scry, physical
playing and victory rules follow rulebook v2.30 pp.24/12/13.

The standard generator captures 96 ordinary Python plays. The Weave-specific
generator captures 96 Third Eye/Scry scenarios and all 768 resulting subset
outcomes, using two mechanically identical aliases to distinguish physical
copies. Both variants, all stances, Strength/Weak/Vulnerable, enemy Block and
two seeds are covered. Tests compare exact HP/status resources, Energy, Block,
piles, completed card/Attack counts, RNG, previews and worker exchange. Four
additional Cut Through Fate setups produce eight target outcomes, proving a
fresh Weave choice occurs before the following draw. Python stores pending
copies outside its ordinary piles; Elixir makes them explicit in holding and
playing zones. Comparisons distinguish those internal checkpoint structures.

Native tests redraw the same played Weave during the originating card's
follow-up reshuffle, then play it normally without the bonus. Other tests kill
one enemy with the first copy, target the survivor with the second using fresh
Weak state, suppress plays under Conclusion, and return unprocessed selected
copies after immediate victory without playing them. Model mechanics preserve
source-copy binding, free play, target scope and the two typed damage addends.

[Budget-based restrictions](../play_budgets.md) and the
[Time Warp Power](time_warp_power.md) now cover its allowance-1/2 Weave cases
separately from the generic block. Virtual Shiv budgets remain unported.
Arbitrary source-card trigger timing and pending attack-status cleanup are
subject to the existing reference distinctions documented for Scry and Cut
Through Fate. Copies/replays, broader replacements and multiplayer remain
unported. These execution tests do not establish learned transfer or completion
of the entire port.
