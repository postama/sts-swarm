# Like Water Power

Module: `Spire.Content.BoardGame.Powers.LikeWater`, key `BGLikeWaterPower`.
At its owner's end-turn event, if the owner is in Calm, queue Block equal to
the current stacks. Other stances, other players' events and enemy-turn events
do not qualify. The shared condition captures eligibility when the event is
recorded; the queued Block body does not re-check stance later. Stack amounts
are captured through ordinary Power binding.

Python `powers/like_water.py`, imported card localization and inspected pinned
`powers/BGLikeWaterPower.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` support the conditional end-turn
Block behavior. Python declares a 999-stack maximum; Java caps its stacking
method at 999, although its raw constructor does not clamp an oversized initial
amount. Elixir follows Python's declared bound for all applications. That
maximum is reference behavior, not a verified printed board-game limit.
Independent printed-card and condition-changing interaction checks remain pending.

The Java hook and Python trigger run before end-turn card callbacks; Elixir
uses the shared selectable end-turn window, following rulebook v2.30 p.12.
The condition-at-queue behavior follows the references. This is not a claim
that a separate official clarification of every cross-ability stance-change
edge case was inspected. Ordinary stance semantics and Block cap follow
rulebook pp.17/24.

108 actual Python callbacks compare all stances, Block 0/19/20, requested
stacks 1/2/3/998/999/1000 and two seeds. Fixtures preserve uncapped Python Block
beside official cap expectations. Comparison is callback resources after
draining Elixir's deferred ability, not full combat timing or RNG parity across
end-turn implementations. Tests verify owner scope, captured eligibility and
stack amount surviving later stance changes/removal, previews and queued-state
exchange. A combat test resolves Like Water and a hand card's Block-removal
ability in either order before discard, producing different legal outcomes.

The shared Power definition includes a typed count maximum; no identity-based
arithmetic or new engine rule is needed. Renaming preserves mechanics. The
playable [card](like_water_card.md) is a separate conversion. Other Power modifiers, copy/replay,
multiplayer and end-of-combat cleanup remain outside coverage; no learned
transfer is claimed.
