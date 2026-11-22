# Physical-card discount grants

`CardCostGrant` supports a typed Energy reduction for one held copy, the current
hand, or the copies marked retained from the previous turn. It snapshots that
set when the grant resolves; it does not discount later draws. Grants stack
per physical copy, floor fixed costs at zero, and leave X payment choices
unchanged, matching Python's retained-cost path. Free-cost grants still take
precedence over reductions for payment.

`Zones.cost_discounts` stores positive amounts for currently held copies only.
Leaving hand clears a copy's discount together with Retain memory; end-turn
discard completion clears all remaining discounts, including on retained
cards. Public observations expose typed Energy amounts; worker serialization
preserves exact per-copy values without a schema version change. The existing
card-cost resolver supplies legality, payment and previews. Cost-ordered discard
also uses these reductions, while preserving the existing source convention
that free-cost waivers do not change that sort key.

The shared `discount_fixtures` generator in `scripts/port_retain_fixtures.py`
accepts an actual Power definition or a generic retained discount. It runs the
actual Python effective-cost calculation and every legal fixed/X play for 360
cases covering retained/unretained copies, reductions, zero floors, Energy,
Miracles and controlled RNG. Deferred source stacks are activated separately
from the queried plays. Native tests additionally verify physical scope,
stacking, typed observations, departure/re-entry, sorting, waiver precedence,
end-turn expiry, strict storage, previews and worker exchange.
