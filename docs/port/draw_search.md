# Unordered draw-pile searches

`ChooseCards` supports `zone: :draw` as a search. Execution reveals the pile's
contents, sorts candidate IDs independently of its stored order, applies the
ordinary typed filter/condition and bounded selection rules, and binds each
selected copy through the existing choice continuation. It does not move or
reorder cards merely by searching. No valid candidates still reveals contents
before skipping the choice. Source/destination movement remains a separate
rule in the selected body.

`Zones.known_draw` records a sorted subset of known physical copies without
assigning them positions. `known_top` remains a distinct top-first prefix.
Search fills the unordered set; ordinary movement, draw and inline Scry
remove departing copies. Public top insertion adds the copy to both forms of
knowledge. Reshuffling an already public discard pile preserves knowledge of
its contents without exposing its new order. Combat observations include the
definitions of known contents; dormant intrinsic abilities are public only
when their associated copy is known.

A preview stops at a chance boundary before inspecting unknown search
contents. Once the contents are known, search choice and removal by selected
ID can be previewed exactly even when order is unknown. Subsequent ordinary
draw, Scry or top-first batch movement still needs top-order knowledge. This
distinction prevents a search from authorizing a future ordered draw preview.
Worker exchange preserves both knowledge fields and rejects malformed sorted
sets, nonmembers and pending searches without fully revealed contents. No
Codec development version changes were made.

The shared `draw_search_fixtures` generator executes Python's actual
`SEARCH_DRAW_TO_PLAY_TWICE` activation and legal search actions for 80 cases of
kind, copyable/replayable/playable flags and opposite pile orders. Native
coverage compares candidate membership, hidden previews, unordered observations,
selection/movement, later draw uncertainty, public definitions, top insertion,
malformed exchange and inline Weave/Scry movement. This verifies search and
information handling; Omniscience's free double play, Exhaust and explicit
shuffle remain separate work.

```sh
python -m scripts.port_card_policy_fixtures --search --output elixir/test/fixtures/draw_search.json
cd elixir
mix test test/draw_search_test.exs
```
