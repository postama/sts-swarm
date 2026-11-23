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
This shared mechanic does not by itself register the remaining replay card families or
claim learned understanding from mechanics exchange.

## Burst active-grant correction

Python's Burst definitions set `blocked_by_power` to their own Burst Power,
preventing another manual or free Burst while a Skill grant is waiting. The
imported text prohibits copying or playing Burst twice, not manually playing
another Burst. Official p.19 says additional multiplication effects wait for
the next valid card. Native Burst is noncopyable, leaves the old Skill grant
waiting, and adds its own grant; it has no active-grant play gate. Each later
eligible Skill consumes only one stack. This is an intentional correction,
not a claim of raw Python parity.

The shared `grant_card_fixtures(names, remove_active_gate=...)` generator retains
raw parent legality and removes exactly that metadata field when requested,
then executes the actual source card, Power and two follow-up probe plays.
Burst's 24 sequences cover both variants, zero/one/two preexisting stacks,
Attack/Skill probes and Block cap. Sixteen sequences retain Python's rejected
parent action beside the corrected legal transition. Separate source-card
fixtures check 16 ordinary plays without an existing grant. Native tests also
check two physical Bursts, no copying Burst, expiry and independent Blind
targets with the physical original's Exhaust destination.

```sh
python -m scripts.port_card_policy_fixtures --grant-cards burst --remove-active-gate --output elixir/test/fixtures/burst_sequences.json
```

Blasphemy uses the same extra-copy count with two copies and ordinary end-turn
expiry. Its native body follows imported text order: grant the next-Attack
multiplier, then Exhaust the draw pile. Python lists those effects in reverse
order. The shared 192 actual bulk-card fixtures establish final zone/resource
and grant parity across mixed retained hands, draw-pile sizes, blocked draw and
seeds; they do not establish parity of the intermediate occurrence window.
Native trace coverage checks the text's grant-first order. Another 24 shared
grant-card sequences verify successive Attack/Skill probes and waiting stacks.
Physical Daze supply return and real Sentinel callbacks are also covered.

```sh
python -m scripts.port_card_policy_fixtures --replays --output elixir/test/fixtures/replay_grants.json
cd elixir
mix test test/card_replay_test.exs
```
