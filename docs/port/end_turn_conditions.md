# Conditional end-turn abilities

Official rulebook v2.30 p.12 lets players choose the order of end-of-turn
abilities. Page 24 defines Ethereal as an end-of-turn Exhaust of a held card.
Imported `BoardGame:BGPanache` says its end-of-turn damage applies if the hand
is empty. These written sources support checking that condition when the
chosen ability resolves, after any earlier end-turn ability's printed work.
Fresh physical Panache verification remains pending; no Java source was consulted.

Panache's structured Trigger therefore contains an ordinary conditional Program
with a live hand-count read, rather than an event-time eligibility filter. The
ability can be chosen even if its body will have no effect. If Ethereal Exhaust
has already emptied the hand, Panache offers its row choice; if Panache resolves
first while a card remains, it does nothing. Ordinary end-turn discard occurs
after the ability window and cannot retroactively enable an earlier Panache.
The same quantity and condition appear in execution and model mechanics.

This intentionally differs from Python's `END_TURN_BEFORE_CARDS` callback with
`max_hand_size=0`, which checks the condition before card end-turn cleanup.
The shared Python row fixtures cover empty/nonempty hands without intervening
abilities, including stacks, Block, Strength, Weak, Vulnerable and Boss targeting.
Focused native tests compare both legal Panache/Ethereal orders using an actual
Dazed return-to-supply, and verify that combined physical Powers leave the hand
before later condition checks. Existing nested reaction-window qualifications
remain in `reactions.md`; this correction does not claim to resolve those.
