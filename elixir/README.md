# Elixir simulator

Run `mix test` and `mix format --check-formatted` here with Elixir 1.18+ and
OTP 27+ (the installed toolchain is Elixir 1.20 / OTP 29). No third-party
dependencies are needed. The simulator runs solo campaigns with a supplied
Acts I–III map. Model training remains outside this implementation.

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
Scry exposes inspected cards through the same known-prefix representation;
explicit before-draw abilities finish before normal draw and the shared roll.
Ethereal, temporary per-copy Retain and selected ongoing Power rules have
focused ports. The catalog notes track source checks and unresolved rules.

Individually converted content begins in `Spire.Content.BoardGame.Cards`.
Definitions and explicit upgrades are maintained in individual modules. Source
evidence, rule corrections and remaining printed checks are recorded in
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

`Spire.Run.board_game/4` wires a prepared solo starter deck and its character
to seeded physical rewards and Neow. Supply the Acts I–III route graphs as
`Spire.RunMap` values. The scheduler supplies the Act IV route when unlocked.
Use `Spire.Run.legal_actions/1` and `Spire.Run.step/2` for progression,
`Spire.Run.observe/1` for public model input, and `Spire.Run.preview/2` for
public consequences and unresolved reveal boundaries. Use `Spire.Run.new/3` with
explicit ordered decks or map tokens for controlled tests.

`Spire.Codec.encode_run/1` and `decode_run/1` exchange complete trusted run
checkpoints at the current development schema. Run actions have separate
`encode_run_action/1` and `decode_run_action/1` functions. Checkpoints preserve
the hidden map, deck order, and RNG for deterministic continuation.
