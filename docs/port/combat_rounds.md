# Public combat round history

`CombatStats.rounds_started` is a typed count available through the existing
combat-history quantity expression. The counter starts at zero before combat,
increments at the player's early turn boundary before opening draws, and stays
unchanged during the remaining start-of-turn abilities, card plays, enemy turns
and end-turn choices. Starting a new combat clears previous combat history.

An explicitly constructed combat checkpoint initializes this counter from its
supplied `turn`, preserving HP-loss history. Combat validation and worker decode
require both representations to agree. A raw `State` without a combat opening
has no started rounds; standalone card-play fixtures explicitly initialize the
round when exercising first-round text. No hidden draw or RNG information is
used, and development codec versions stay fixed.

The existing actual Python fixed-intent multi-turn replays now verify this
quantity against Python's `state.turn` at every checkpoint. Native coverage
checks explicit checkpoint initialization, later rounds, unrelated events,
resource-history preservation and rejection of inconsistent worker checkpoints.
This supplies Dramatic Entrance's first-round conditional through shared typed
quantities, without content-name dispatch.
