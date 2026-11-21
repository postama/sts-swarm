# Foresight card

`Spire.Content.BoardGame.Cards.Foresight` defines cost-1 Watcher uncommon Power
cards. Base applies three Foresight stacks; the upgrade applies four. Application
uses ordinary `PowerChange` and physical Power-card placement. There is no
immediate Scry: the ongoing Power waits for the next explicit before-draw event.
Additional copies combine their stack counts while keeping separate physical
cards in the Power zone.

Python `cards/foresight.py`, imported localization and inspected pinned
`cards/BGPurple/BGForesight.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, counts, upgrade, kind
and uncommon rarity. The text explicitly says before drawing. Elixir's shared
exception window implements that timing independently of ordinary start
abilities. Pinned Power code records a concern about finishing inspection before
rolling; independent printed-card inspection remains pending. See the
[Power evidence](foresight_power.md) and [before-draw timing](../before_draw.md)
for the reference comparison limits.

Sixteen actual Python card plays verify costs, no immediate resource/draw
effect, persistent placement, unchanged RNG, previews and worker exchange.
Native tests verify the three/four stack grants and no immediate decision.
Another test plays both physical copies, spending two Energy and combining
their ongoing count to seven. On the next turn they inspect seven of eight
draw cards before any new draw or die result. Keeping the window produces an
exact known draw followed by a roll chance boundary; discarding it leaves an
unknown card followed by a reshuffle, and the preview stops at the draw.
Neither physical Power can be selected or recycled into that reshuffle.

The following turn repeats the before-draw event and clamps the seven-stack
inspection to the six remaining draw cards, preserving both physical Powers
and their shared stack count. These full Elixir turn interactions supplement
the isolated Python callback comparisons; they are not a claim of full Python
turn timing parity. Definition renaming preserves mechanics and numeric stack
values. Forced Scry autoplay, multiplayer, passive draw replacements and complete
end-of-combat cleanup remain separate scope; no learned transfer is claimed.
