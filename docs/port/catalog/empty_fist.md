# Empty Fist

Module: `Spire.Content.BoardGame.Cards.EmptyFist`. Common Watcher Attack,
cost 1, hit for 2 (3 upgraded), then enter Neutral and discard. The hit keeps
the old stance's bonus. Leaving Calm grants Energy only after payment and the
hit; leaving Wrath removes the bonus from later hits and avoids its end penalty.

Python `cards/empty_fist.py` and inspected Java `BGPurple/BGEmptyFist.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on order, cost, damage and
upgrade. Java uses external `ChangeStanceAction` and a visual
`NotStanceCheckAction`; those external implementations were not inspected.
Independent printed-card checks remain pending. Shared timing, victory and
stance rules follow rulebook v2.30 pp.12/13/17.

The definition composes one hit and the ordinary Neutral transition.
384 actual Python cases use the shared hit-before-stance matrix with all
stances, hit modifiers, Block, Energy 0/1/2/6 and two seeds. They compare
legal/rejected plays, resources, order, zones, RNG, previews and exchange.
The fixture refactor preserves Eruption's existing output. Lethal fixtures
retain Python's raw post-victory exit/refund; Elixir stops before both when
the final enemy dies. A living second enemy permits normal completion.
A full Eruption/Empty Fist/Flying Sleeves turn verifies that Wrath benefits
Empty Fist's own hit and ends before later hits and end-turn damage. Renaming
does not change mechanics. Copy/replay, passive modifiers and end-of-combat
cleanup remain outside coverage; no learned transfer is claimed.
