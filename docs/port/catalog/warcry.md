# Warcry and upgrade

Module: `Spire.Content.BoardGame.Cards.Warcry`.
Common Ironclad Skill, cost 0. Base draws 2 cards; upgrade draws 3.
Then choose one hand card, if any, and put it on draw-top. Finally Exhaust.
The chosen copy can be old or newly drawn; leaving hand clears its Retain memory
while its top-deck identity becomes known.

Python `cards/warcry.py` and pinned Java `cards/BGRed/BGWarcry.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` supply values, order and metadata.
Independent printed base/upgrade checks remain pending.

`scripts.port_warcry_fixtures` captures 48 Python scenarios across variants,
0/1/4 draw cards, old hand card present/absent, draw enabled/blocked and two
seeds. Tests compare all final selections and ordered piles, Energy, Retain
memory and exact RNG through reshuffles. Initial unknown draws stop previews;
the subsequent public selection previews exactly and preserves known top.
Card and pending-choice serialization and renaming invariance are checked.

## Dark Embrace timing correction

The fixture also retains the actual Python interaction: after playing Dark
Embrace and Warcry with an old card and draw pile `[a,b,c]`, Python has already
exhausted Warcry and drawn through Dark Embrace before the top-deck decision.
Its choices are `old,c,b,a`. Elixir's choices are `old,c,b`: Warcry remains
in the playing area until the printed top-deck step completes. Its cleanup
Exhaust then queues Dark Embrace, which draws the newly selected known top
exactly.

This is intentional under rulebook v2.30 p.12 ordered printed text before
cleanup and triggered-ability timing. The p.18 Tantrum/Rushdown FAQ reinforces
printed placement before triggered draws. The full Elixir catalog test checks
both an old and a newly drawn selection, resulting memory cleanup and the exact
Dark Embrace preview. Simple no-Power fixtures establish parity; they do not
conceal this interacting timing correction.

Copy/replay behavior and independent printed verification remain separate work.
