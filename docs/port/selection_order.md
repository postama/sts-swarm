# Selected-copy ordering

`ChooseCards.order_by` is `source` by default. `energy_desc` applies selected
copies in descending current Energy cost, with stable source-order ties. The
choice action remains a canonical subset; the definition determines its
processing order. Simultaneous timing still moves all copies before dispatching
their occurrence window, regardless of the order in the destination pile.

This preserves the explicit sort in the pinned Java `BGConcentrateAction` and
Python `_discard_chosen_hand(..., sort_by_cost_desc=True)`. It is reference
behavior; independent official evidence for requiring this physical pile order
remains pending and must not be implied by reference parity.

Ordering requires a private catalog snapshot. Costs are the shared typed card
cost expressions, evaluated with current state, owner and physical copy bindings
and the copy's retained-last-turn context before any selected copy moves. The
model-facing tree explicitly records the criterion. No identity-based sort or
cost table is maintained. [X-cost cards](x_costs.md) now sort after fixed-cost
cards, matching the reference's -1 ordering without encoding negative Energy.
Other discount statuses remain separate ports and must extend the same cost
context when implemented.

Tests verify distinct costs, stable ties, conditional retained-copy costs,
pending choice exchange, exact previews, and rejection without required catalog
context. Existing choices retain source order unless explicitly changed by
their catalog definitions; each such choice's source fidelity still requires
its own audit.
