# Survivor and upgrade

Module: `Spire.Content.BoardGame.Cards.Survivor`.
Basic Silent Skill, cost 1. Base grants 2 Block; upgrade grants 3.
Both then choose one remaining hand card to discard, if any. The definition
composes ordinary Block, a bounded choice and shared manual-discard movement.

Values and metadata follow Python `cards/survivor.py` and pinned Java
`cards/BGGreen/BGSurvivor.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`.
Independent printed base/upgrade verification remains pending.

`scripts.port_survivor_fixtures` records 12 scenarios across base/upgrade,
0/1/3 eligible hand cards and 0/19 Block. Tests compare all chosen subsets,
hand cards, Energy, copy memory and discard membership. Raw Python discard
order/Block remain in the fixtures beside the corrected expectations.

Rulebook v2.30 p.12 resolves printed text before cleanup. Python instead places
Survivor in discard before asking for its pending discard choice. Elixir keeps
Survivor in the playing area until the chosen discard resolves, producing
`[chosen card, Survivor]` rather than Python's `[Survivor, chosen card]`.
This is an intentional order correction; exact seed-coupled reshuffle results
must not be claimed identical when initial pile order differs. The other
correction is the already documented official player Block cap of 20.

Manual-discard abilities queue through the shared reaction system. End-turn
discard and ordinary played-card cleanup are distinct reasons and do not
activate manual-discard abilities. Full interacting catalog checks are recorded
with the entities whose manual-discard abilities are being exercised.
