# Fixed-intent combat phases

Authority: rulebook v2.30 pp.12-13 specifies reset/draw/start abilities, Play,
end-of-turn abilities, chosen discard order, enemy Block removal, enemy actions
and immediate combat termination. The current scheduler supports one player,
multiple enemies with an explicit action order, and fixed compositional intents.
It is a base phase port, not complete enemy AI or full board-game coverage.

`Combat.new/6` creates a validated configuration; `Combat.start/1` shuffles the
initial deck and reaches the first Play/reaction decision. `legal_actions/1`
exposes card plays, reaction choices, End Turn and individual discard choices.
`step/2` resolves one choice and automatically advances until another decision
or terminal boundary. Reactions prevent ordinary card play in every phase.
Enemy-start/end windows are explicit, and a killed enemy skips its intent.

Player Block resets before the next draw; enemy Block resets before any enemy
acts. Start-of-turn and first-turn start-of-combat abilities share a window
after drawing, matching the printed order. Python `_start_turn` executes its
TURN_START trigger before drawing; source-specific effects depending on that
ordering need corrected expectations, not blind parity. The current source
tests establish the printed timing with a hand-count-dependent start ability.
[Explicit before-draw abilities](before_draw.md) have a separate event and
resumable phase after reset; only definitions with that explicit timing use it.

End-of-turn abilities finish before discard choices. Discard order is a legal
choice because it can affect future pile behavior. Python exposes a combined
EndTurn and discards in hand order; parity replays choose that same order while
Elixir can represent other printed-legal orders. Base [Retain](retain.md) now
keeps marked definitions out of discard; Ethereal and retention-grant exceptions
still need their own port before converting affected catalog entities.

## Evidence and exchange

`scripts.port_combat_fixtures` generates six fixed-intent Python replays with 69
transitions across setup, card play and turn cycles. Tests compare all supported
resource/zone fields, RNG, turn count, outcome and base Play-phase legal choices.
Observations expose visible resources and card mechanics while omitting RNG and
hidden draw order. This is not parity for unported Python GameState fields.

Additional tests cover phase barriers, simultaneous start choices, chosen
discard order, separate Block resets, enemy interruption, serialized pending
phase checkpoints and independent worker execution. Preview advances only
through deterministic prefixes and stops before future draws. Exact transition
helpers are shared with execution; no separate damage arithmetic is used.

Complete core combat checkpoints use the current [versioned schemas](serialization.md),
containing versioned state/catalog envelopes and structured enemy rules.
Pending phase, remaining enemies, acting enemy and reaction queue survive a
round-trip. Full private checkpoints are for trusted replay/worker use only.

## Remaining scope

[Shared die rolls](die.md) have a separate verified port. Die manipulation,
special enemy transitions and boss/row
ordering derivation, prebattle rules, retention/Ethereal, ongoing powers,
status duration and immunities, copying, forced plays during Scry, fatal rescue,
on-death summons/revival, combat-end resets/rewards and run integration remain
pending. [Die-selected/scripted patterns](enemy_patterns.md) now have their own
verified port. The broad catalog remains unported and
model training has not started.
