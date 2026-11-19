# Explicit selection timing and discard actions

Chosen-card rules now declare `ordered` or `simultaneous` timing. Ordered
bodies retain their sequential occurrence states. A simultaneous selection is
restricted to the same public-zone card movement for each selected copy,
ending in discard or Exhaust. All copies move before one shared reaction
window records their facts. This is explicit mechanics data, not inference
from an entity name or invisible queue order.

Manual movement records both per-card discard facts and a discard-action fact.
A simultaneous selection of multiple cards is one discard action; an empty
selection is none. Independent manual movement calls are separate actions.
End-turn discard and played-card cleanup are not manual discard actions.
Turn counters separately expose discarded-card count and discard-action count.

The reaction window updates aggregate counters before matching its abilities.
Within one window the controller can order available reactions, while already
pending older windows keep priority. Printed card continuations and cleanup
still finish before reactions resolve.

Python's `_discard_chosen_hand`, `MANUAL_DISCARD` and `DISCARD_ACTION`
provide the distinct scope references. Rulebook v2.30 p.12 supplies the
printed-text-before-triggered-ability boundary. Specific cards still require
their own timing/source review; this primitive does not establish every
replacement or per-copy resolution-order rule.

`scripts.port_discard_batch_fixtures` probes actual Python trigger scopes for
0/1/2/3 discarded cards. Tests compare Energy/Block probe outcomes and final
piles. Additional tests verify batch versus ordered predicates, selectable
reaction order, excluded end-turn/cleanup actions, exact previews and strict
timing serialization. Arbitrary complex simultaneous effect bodies are rejected.

Rule/trigger/card/catalog/state schemas are versioned with the timing field;
see [serialization](serialization.md). Copy resolution order, mixed-source
transfers and replacement rules remain separate ports.
