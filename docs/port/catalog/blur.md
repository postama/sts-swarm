# Blur

Module: `Spire.Content.BoardGame.Cards.Blur`. Uncommon Silent Skill,
cost 1. Gain 2 Block (3 upgraded), then gain a separate 1 Block if at least one
card was manually discarded this turn. The bonus is conditional, not scaled by
the number discarded. Each grant uses the shared Block cap and consequence
resolver; they remain distinct effects in the model-facing program.

Python `cards/blur.py`, inspected Java `cards/BGGreen/BGBlur.java` and
`actions/BGGainBlockIfDiscardAction.java`, pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`, agree on cost, base/upgrade values,
ordering, current-turn discard condition and fixed bonus. Java confirms
rarity/character and separately applies Block modifiers to the bonus. Independent
printed-card checks and the shared Dexterity/modifier ports remain required.

`scripts.port_blur_fixtures` captures 48 Python scenarios across versions,
zero/one/two discarded cards, Block 0/18/19/20 and Energy 0/1. Earlier discards
use the actual Python manual-discard operation. Tests compare play legality,
resources, piles, counters, exact previews and state/definition exchange.
Raw Python Block is retained beside the official cap-20 correction from
rulebook v2.30 p.24. Traces verify one versus two printed grants and their
actual capped gains.

A full-catalog Prepared sequence enables the conditional grant. Resetting turn
counters on the otherwise identical pre-Blur state disables it even while the
discard pile remains nonempty. This verifies that the definition reads the
shared current-turn event counter, rather than inferring a discard from pile
contents or dispatching on the preceding card's name. Definition renaming
preserves mechanics; these correctness tests are not learning evidence.
