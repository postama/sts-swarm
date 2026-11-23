# Branching on the actual drawn card

`Spire.DrawBranch` draws one physical card through the ordinary draw resolver,
then tests its immutable traits with `CardFilter`. It executes one of two
structured programs after mandatory draw callbacks finish. A blocked or empty
draw takes the unmatched branch; an unrelated Skill already in hand cannot
satisfy it. A mandatory callback can move the drawn card out of hand without
changing its identity for this check.

This preserves Python's draw-result continuation used by Escape Plan. Ordinary
triggered abilities remain deferred, per rulebook v2.30 p.12; a lethal mandatory
callback stops later printed effects. Hidden draws stop preview before the
filter is tested and expose the unresolved structured branch rather than the
hidden card's kind. Public known-top draws resolve normally. Worker exchange
preserves both branches without adding runtime state or changing schema versions.

Matched branches also bind `CardRef.relative(:drawn)` to the actual physical
copy, after its mandatory draw callback. This binding is scoped: nested draws
bind their own copy and cannot overwrite their parent's reference. An empty or
blocked draw executes only the unmatched branch, without inventing a card
binding. The model-facing rule explicitly declares this binding; worker
serialization preserves it on the current development schema. Native tests
cover nested physical movement, empty/blocked draws and worker exchange.

The shared `branch_fixtures` generator in `scripts/port_draw_fixtures.py` accepts
actual card definitions, with a generic Skill-Block probe as its default. It
varies all card kinds, draw/discard/empty sources, draw prohibition, Block,
Dexterity and controlled RNG. Raw Python Block is preserved beside the official
20-Block cap correction. Native coverage checks mandatory movement, deferred
abilities, hidden previews and lethal draw interruption.

Escape Plan's base uses this branch to grant one printed Block only after
drawing a Skill. Its upgrade instead grants that Block unconditionally before
drawing. Both include the shared card Block bonus. The 480 actual-card cases
distinguish those orders, including blocked and empty draws. Imported text
confirms the distinction; fresh printed numerical verification remains pending.

Regenerate the shared probe or actual-card fixtures with:

```sh
.venv/bin/python -m scripts.port_draw_fixtures --branch
.venv/bin/python -m scripts.port_draw_fixtures --card escape_plan
```
