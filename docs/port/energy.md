# Energy gain, loss, and payment

Authority: official rulebook v2.30 p.24 Energy (maximum six) and p.12 Pay
(pay the card's Energy cost before resolving it). Python references are
`_gain_energy`, `_spend_card_energy`, and `LOSE_ENERGY` in `game/engine.py`.

Gains clamp at six and loss effects floor at zero. Payment is distinct: it
requires the full quantity to be available, rejecting an unaffordable operation.
All use Energy units and report the actual signed change from execution.
Tests cover all Energy values 0..6, zero/large amounts, unaffordable payments,
state preservation, effect-order differences, and shared preview arithmetic.

Cost modifiers, X payment snapshots, turn resets, energy retention and legal
card-action integration are still pending. This resource primitive does not
implement card play by itself. No new catalog entry is claimed.
