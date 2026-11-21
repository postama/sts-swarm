# Blade Dance

`Spire.Content.BoardGame.Cards.BladeDance` registers `BGBladeDance` and
`BGBladeDance+`. Both cost one Energy and are common Silent Skills. The base
gains two Shivs; the upgrade gains three. Both use the shared typed
[Shiv gain](../shivs.md), including immediate overflow attack/skip decisions,
then discard their physical card after resolution.

Python `cards/blade_dance.py`, imported English card descriptions and pinned
`cards/BGGreen/BGBladeDance.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on these values and metadata.
Independent printed-card verification remains pending. The shared five-token
limit, immediate excess use and separate non-card Attacks follow official
rulebook v2.30, printed pp.17–18. The already documented Python aggregate-pool
and card-cleanup timing differences remain explicit.

`scripts.port_blade_dance_fixtures` records 96 actual Python plays across both
variants, initial pools 0/3/4/5, use/skip/mixed overflow policies, Accuracy 0/2
and two seeds. Tests compare settled pool counts, hit outcomes, status tokens,
Energy, Attack/card counts, piles and RNG after resolving overflow and using a
stored token. Intermediate Elixir checkpoints verify the capped pool, excess
decision count and suspended physical cleanup rather than claiming raw Python
timing parity. Every action checks exact preview, serialized combat and action
round trips. Native cases verify affordability, upgrade quantities, name
invariance and actual Accuracy-card interaction with three separately used
tokens.

This does not establish printed-card verification, complete Silent coverage,
multiplayer component sharing, potion/copy/replay interactions or learned
transfer. Other Shiv-producing cards remain separate conversions.
