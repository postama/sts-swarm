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

Establishment uses this grant in a stacked `turn_start` Power. Imported card
text explicitly says "Start of turn"; the imported Power text says it starts
next turn. Native installation therefore schedules the first grant at that
next post-draw, post-die ability window (official v2.30 p.12), without a live
passive discount during the installation turn. Python instead keeps new stacks
in `pending_power_stacks`, activates them at end turn and queries them passively.
The basic-card fixtures preserve both raw dictionaries and the combined native
installed-stack view. Timing tests verify no immediate discount even for cards
already marked retained, one grant per subsequent round, newly drawn exclusion,
stacked physical Powers and actual Protect payment. The actual Establishment
Power also runs all 360 shared cost/payment scenarios. Fresh printed numerical
verification remains pending; Python parity alone is not printed-card evidence.

Regenerate the shared and actual-Power cases with
`python -m scripts.port_retain_fixtures --discounts` and
`python -m scripts.port_retain_fixtures --power establishment`. The basic-card
generator accepts `--include-pending-powers` for deferred source Power stacks.
