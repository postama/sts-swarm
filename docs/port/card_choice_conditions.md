# Live conditions on card choices

`ChooseCards` combines its immutable `CardFilter` with an optional live
`Condition` bound separately to each candidate physical copy. Both predicates
must hold. This keeps runtime facts such as an already-granted Retain effect
out of immutable card traits. Event quantities, Power stacks and target/card
bindings use the existing typed binding paths. Pending snapshots are checked
against both predicates during worker exchange and resolution; stale candidate
lists are rejected. Development schema versions stay fixed.

The first use excludes previously retained copies from a bounded Retain picker,
beside the immutable exclusion of cards with their own Retain text. Ethereal
cards remain eligible, matching Python's chosen-retention path and the existing
temporary Retain-grant policy already used by Meditate. The actual source
picker excludes innate and forced Retain, and selected cards persist through
the normal end-turn discard boundary.

The parameterized `retention_fixtures` generator in
`scripts/port_choice_fixtures.py` accepts an actual Power or a generic retention
capacity. Its 48 probe scenarios enumerate legal subsets of mixed hands,
including empty hands and existing grants. The source enemy phase is mocked
after final discard; native tests stop at that same boundary with a generic
event, without porting enemies. Forced/inherent Retain, Ethereal handling,
selection, physical order, retention memory, previews and serialization are
compared. A deterministic empty source picker is collapsed to the existing
automatic no-candidate path. Native tests also verify stale-snapshot rejection.

Well-Laid Plans represents Python's inline `RetainCard` Power as one stacked
end-turn choice, granting at most one/two cards per physical base/upgraded copy.
Sixteen actual card plays verify cost, stack application and persistent Power
placement; 48 actual-Power scenarios repeat the source chooser coverage. Native
full combat tests verify combined physical capacities, repeated rounds and
renewing a grant on a previously retained copy. Temporary grants are distinct
from last-round retention memory: the latter alone does not exclude a candidate
or protect an Ethereal copy at the following end turn. End-turn reactions use
the existing shared window and nesting policy; this addition does not settle
the broader documented nested-Ethereal-draw ordering questions.

Regenerate the shared picker and actual Power fixtures with:

```sh
.venv/bin/python -m scripts.port_choice_fixtures --retain
.venv/bin/python -m scripts.port_choice_fixtures --retain-power well_laid_plans
```
