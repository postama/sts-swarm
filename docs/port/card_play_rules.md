# Filtered card cost and cleanup rules

`CardPlayRule` is an immutable Power capability with a structured `CardFilter`,
a cost policy (unchanged/free), cleanup policy (unchanged/Exhaust), and literal
stack consumption at card start. Definitions, public Power mechanics and strict
worker exchange preserve those separate fields. It never dispatches on a card
or Power name. Schema numbers remain unchanged during development.

`CardCost.effective/4` applies matching free rules identically for legal actions
and execution, after binding the card's ordinary cost. A waived X card keeps an
explicit X=0 choice; it cannot spend Energy or Miracles to increase X. A zero-cost
fixed card also consumes matching one-use rules. Python consumes every matching
one-use Power, including on free autoplay; non-card Attacks consume none.
Persistent matching rules can make Skills free and route them to Exhaust without
spending their Power stack. End-turn duration uses the existing expiry scheduler.

Cleanup destination is captured at card start, before source consumption or
printed text. Both manual and free plays preserve it across serialized choices,
even if the Power is removed before completion. The catalog's immutable card
definition is unchanged. Printed text that already moves the physical card still
wins over ordinary cleanup through the existing card lifecycle.

Authority: official rulebook v2.30 p.7 describes X as Energy actually spent;
imported Madness and Swivel text specifies the next card/Attack this turn costs
zero. Python's actual free-card, free-Attack and Corruption Power definitions
supply starting references for capability composition, maximum stacks, source
consumption and Skill Exhaust. Fresh printed-card checks, including Corruption
whose imported localization is absent, remain explicit in catalog entries.
The written sources inspected do not separately establish consumption of all
simultaneous overlapping waivers or their consumption by autoplay; these remain
Python conventions pending clarification, not official verification claims.

`scripts.port_card_policy_fixtures` shares 108 synthetic-card scenarios against
those actual Python Powers. Tests cover every fixed/X payment outcome and type,
Miracle affordability, zero costs, simultaneous sources, free autoplay, persistent
Exhaust, choices after source removal, invalid exchange and end-turn expiry.
No card entry is complete solely because its underlying capability is tested.
