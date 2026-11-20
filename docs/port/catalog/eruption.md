# Eruption

Module: `Spire.Content.BoardGame.Cards.Eruption`. Basic Watcher Attack,
cost 2 (1 upgraded). Hit for 2, then enter Wrath, then discard normally. The hit
uses the stance before entry; an already-Wrath play includes its existing bonus.
Leaving Calm refunds 2 Energy only after payment and the hit. That refund cannot
make an otherwise unaffordable play legal.

Python `cards/eruption.py` and inspected Java `BGPurple/BGEruption.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on damage, order, cost upgrade
and metadata. Java delegates entry to external `ChangeStanceAction`, not
independently inspected. Shared stance and timing rules follow rulebook v2.30
pp.12/17; p.13 stops resolution at immediate combat victory. Independent
printed-card checks remain pending.

The definition composes one ordinary hit group and a shared stance transition.
384 actual Python cases span all stances, four modifier combinations, Block,
Energy 0/1/2/6, both versions and two seeds. Tests compare legal/rejected plays,
resources, hit-before-entry order, change facts, piles, RNG, previews and exchange.
Fixtures retain Python's post-lethal transition/refund: Elixir intentionally
stops before both when the last enemy dies. A living second enemy permits the
transition and refund. A Tranquility/Eruption/Flying Sleeves sequence verifies
Calm exit Energy and the Wrath bonus on subsequent hits. Mechanics remain
invariant under renaming. End-of-combat cleanup, copy/replay and passive modifiers
remain outside coverage; no learned understanding is claimed.
