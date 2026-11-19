# Dark Embrace Power

Module: `Spire.Content.BoardGame.Powers.DarkEmbrace`.
Each Exhaust event for the owner draws cards equal to this Power's stacks.
Both event matching and resolution require a living enemy. Draws and hidden
previews reuse the shared draw rule; no source-name branch exists in execution.

The official rulebook v2.30 p.18 explicitly confirms Dark Embrace drawing after
end-turn Ethereal Exhaust and the new cards' end-turn/discard exception.
The pinned `powers/BGDarkEmbracePower.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` and Python
`powers/dark_embrace.py` provide stack scaling and living-enemy guards.
Independent printed Power-card and upgrade image checks remain pending.

`scripts.port_dark_embrace_fixtures` records six actual Python Power outcomes
across 1/2/3 stacks and two draw-pile sizes. Tests compare ordered hands, draw
and Exhaust piles, preserve queued state through serialization, and stop model
previews before hidden draws. Full card-play/Ethereal integration is covered by
the [separate Dark Embrace card conversion](dark_embrace_card.md). No passive Power modifiers, copy
replays or multiplayer behavior are established by these comparisons.
