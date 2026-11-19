# Elixir simulator

Run `mix test` and `mix format --check-formatted` here with Elixir 1.18+ and
OTP 27+ (the installed toolchain is Elixir 1.20 / OTP 29). No third-party
dependencies are needed. The project is not yet a playable simulator and no
model training runs here.

The current core includes immutable resources and card zones, Python-compatible
RNG, typed quantities, atomic resource effects, ordered composition, conditions,
repetition, draws, reshuffles and deferred reactions. `Resolver` returns consequences from execution.
`Program.preview` returns exact deterministic prefixes and stops before unknown
draws. `CardPlay` adds base legal plays, costs, physical-card placement, cleanup
and terminal interruption. `Combat` schedules fixed-intent single-player turns
with explicit reaction/discard decisions and multiple enemies. Ordinary Strength,
Weak and Vulnerable feed shared hit groups. Die-selected/opening/looping enemy
patterns share compositional programs. Pre-lock controls support tentative
changes and rerolls; Retain keeps per-copy memory and snapshots it for play.
Ethereal, advanced powers and full catalog/run coverage remain pending.

Individually converted content begins in `Spire.Content.BoardGame.Cards`.
Its registry currently contains Heavy Blade and its explicit upgrade. Base
printed evidence and the upgrade's remaining printed check are recorded in
`../docs/port/catalog/`; registration alone does not establish completeness.

`State.observe/1` excludes RNG and hidden draw order. `Codec.encode_state/1`
serializes complete core state for trusted workers, including private data;
it must never be used as model observation. Rules serialize separately with
`Codec.encode_rule/1` and retain their compositional mechanics and units.
`Codec.encode_combat/1` includes the core catalog, phase checkpoint and pending
choices for worker/replay exchange; use `Combat.observe/1` for visible features.

See `../ELIXIR_PORT_GOAL.md` and `../docs/port/README.md` for scope, evidence,
replay requirements and the outstanding checklist. The frozen Python scope
remains the completion target; passing core tests does not establish port
completion or learned understanding.
