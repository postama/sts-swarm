# Multiplication grants and original continuation

`CardPlayRule.copies` is a typed count of extra free plays. A matching rule with
positive copies consumes one Power stack at the original's start. Only an
eligible copyable/replayable Attack or Skill reserves a grant. One grant is
reserved even when multiple are present; copies cannot consume other grants.
Unspent stacks remain for the next valid card and expire through the ordinary
Power end-turn duration. No content keys dispatch execution.

Official rulebook v2.30 p.19 requires one multiplication effect per card,
additional effects to wait, copies to play first, and the original to stay
outside hand/discard until it resolves. `CardReplay` stores an unbound original
body and its paid X, Retain, and manual-play inputs. Independent `CardCopy`
plays run first, separated by reaction checkpoints; the original then binds
its own card context against the live state. Physical cleanup remains the
original caller's responsibility, preserving manual and autoplay destinations.
Nested target/Scry choices and reaction continuations serialize without a
Codec development version change.

Each copy chooses a fresh target. The original retains its initially selected
target if alive; if that enemy died during a copy, the original selects among
surviving enemies (automatically when one remains). The original's ordinary
body is already committed, so it does not consume another budget or recheck a
new no-more-cards restriction at resume. Copies use normal play restrictions.
Generic reaction checkpoints still wait for all pending abilities, including
unrelated abilities already pending; that existing timing limitation remains.

Python gives triple-Attack grants precedence over double-Attack grants. The
shared selector therefore prefers the larger extra-copy count; equal counts
use stable Power-key order. Rulebook p.19 establishes one effect per card but
does not specify precedence between different multipliers. This source
precedence is retained as a source-qualified convention, not independently
verified official precedence. Per-copy Exhaust cleanup retains the unresolved
question documented under [free card copies](card_copies.md).

The shared `replay_grant_fixtures` generator executes actual Python Double
Attack, Triple Attack and Burst Power definitions through `PlayCard` and
`ReplayCard`. Its 288 nonterminal fixed-cost cases vary Attack/Skill,
copyable/replayable flags, simultaneous stacked grants, and starting Block.
They verify final effects, payment, counters, grant consumption and physical
cleanup, with the existing official Block cap correction. These fixtures do
not claim timing or independent target parity: native timing follows p.19's
copies-first requirement instead of Python's original-first repetition.

Focused native scenarios verify retargeting after a copy defeats the original
target, Envenom reactions before the original, X inheritance, free autoplay,
nested Third Eye/Scry continuations, preview parity and worker round trips.
This shared commit does not register the remaining replay card families or
claim learned understanding from mechanics exchange.

```sh
python -m scripts.port_card_policy_fixtures --replays --output elixir/test/fixtures/replay_grants.json
cd elixir
mix test test/card_replay_test.exs
```
