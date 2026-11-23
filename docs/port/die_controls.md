# Pre-lock die controls

Rulebook v2.30 p.12 requires die-changing abilities to resolve before other
start abilities. The pinned Java Abacus/Toolbox implementations and Python
modifier actions additionally provide tentative adjustment/cancellation before
locking. Gambling Chip spends immediately when rerolling. The selector UI in
Python holds its potion until a changed face is locked.

The reusable control definition has an operation (adjust, reroll, select),
signed adjustment, condition and combat-use limit. Instances and usage are
separate. Adjustments wrap around 1..6, operate on the initial roll, and can
be undone. Switching controls cancels the previous tentative choice. Only the
committed provider spends a use on lock. Rerolls spend immediately, consume the
shared RNG, reset the initial face and cancel tentative adjustments.

Combat pauses in a die-change window when controls are available. Ordinary
card/end-turn actions are unavailable there. Tentative faces update selected
enemy intents, but intent effects and die/start abilities wait until locking.
A reroll preview exposes six equal outcomes and never samples the hidden RNG.
Already-open windows still permit an explicit lock after their last reroll is
spent; later rounds skip a change window when no controls remain available.

## Evidence

`scripts.port_die_control_fixtures` uses the Python Abacus, Toolbox, Gambling
Chip and selector-potion implementations as reference inputs: 72 scenarios
with 288 action transitions across 12 seeds. Tests compare tentative/initial
faces, lock state, selected enemy action, delayed intent Block, RNG, available
choices and usage. Additional tests verify commitment ownership, reversibility,
cross-RNG preview invariance, persistence across rounds, and serialized pending
windows. Pinned Java sources consulted:

- `relics/BGTheAbacus.java`
- `relics/BGToolbox.java`
- `relics/BGGamblingChip.java`

This is a shared-mechanic port, not completion of those catalog entities.
Printed-card verification, payment/shop/run behavior, selector-potion inventory
consumption and mixed selector/adjustment source-priority discrepancies still
need their entity-specific review. The fixtures deliberately avoid ambiguous
mixed selector/adjustment commitment. The generic engine records the provider
the player actually selected rather than inferring it from the final number.

The fixed [development schema](serialization.md) includes controls, usage and
pending provider identity in both full-state and standalone records. Other active-ability windows, per-room/turn
budgets, die-ability copying and enemy reactive rerolls remain outstanding.
