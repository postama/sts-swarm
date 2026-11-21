# Immediate Scry-discard rules

Card definitions may carry `on_scry_discard`, an optional structured rule that
executes while resolving a selected Scry discard. Its timing is distinct from
ordinary deferred intrinsic triggers: it finishes before processing the next
selected copy and before resuming the originating card's remaining text. The
rule runs before physical discard so it can replace that discard with play. Owner,
physical source copy and a one-count event quantity bind through shared rules.
The callback may use ordinary effects, choices or the free-play lifecycle.

When a selection contains such a definition, all selected copies leave the
draw pile together and enter the public `scry` holding zone. Their order is the
revealed top-first order. Each copy's immediate rule executes from that holding
zone. If the copy remains there afterward, its per-copy finish boundary moves
it to discard. A replacement play instead moves directly to playing and normal
cleanup, without a false Scry-discard fact. Later selections remain outside draw/discard while
earlier callbacks or forced plays suspend. They cannot accidentally appear in
an earlier callback's draw, reshuffle or discard recovery. The holding zone is
observable with copy mechanics; unknown draw cards remain private. Public-zone
location predicates and count snapshots can refer to the holding zone.

Selections without immediate rules retain the existing simultaneous discard
path and its shared event window. General discard/Scry-discard facts remain
deferred; this port does not run every queued trigger in the middle of printed
text. The explicit immediate field describes the timing exception.

`FinishScry` carries the physical IDs owned by one selection. It returns that
selection's unprocessed holding copies to discard if an immediate effect ends
combat, without executing their remaining printed callbacks. It preserves
nested selections' holding sets. Free-card cleanup and the originating card's
cleanup still run, while remaining ordinary printed effects stop at victory.

## Evidence and limits

The reference requirement is Python's `_resolve_scry_discards` and
`_play_scry_autoplay`: selected cards leave the draw pile first, and their
immediate effects, target choices and nested plays precede the parent
continuation. The pinned Weave implementation and
`BGPlayCardFromDiscardPileAction` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` use a Scry discard callback and limbo
play. This is timing/mechanism evidence, not fresh printed Weave verification.
Rulebook v2.30 pp.12/13/24 supplies ordinary playing, immediate victory and
preserved Scry order. The new holding zone is an explicit simulator structure;
it is not a new printed board-game pile.

Five native tests verify multiple selected copies, delayed target choice,
observable held mechanics, no hidden draw disclosure, callback-visible held
counts, free cleanup before later discard, nested Scry ownership, blocked
autoplay fallback, immediate-victory return without future effects, exact
previews and state/combat/rule exchange. Existing Scry Python fixtures still
verify the ordinary subset path. New card fields and zone membership are
strictly versioned rather than silently dropped during decoding.

The [Weave catalog evidence](catalog/weave.md) separately records its Python
replay comparisons and remaining budget/trigger limitations. Broader forced-play replacements, copies/replays,
multiplayer and end-of-combat reset remain separate work. No learned transfer
is inferred from these execution tests.
