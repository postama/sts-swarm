# Core state and rule exchange

`Spire.Codec` implements JSON envelopes with `kind`, `schema_version`
and `payload`. Rules use version 37; triggers version 38; cards/catalogs version 41
(including intrinsic abilities, Ethereal and recovery eligibility); enemy patterns
use version 36. These revisions add captured typed X quantities and explicit
X-cost card definitions, and preserve typed event actor/target bindings and
area Poison's required `random_target_order` scarce-allocation convention and actor-role filters.
Combat version 5 adds a resumable before-draw ability boundary;
it preserves
the pending Wrath end-damage boundary, end-turn protected copies and causal reaction IDs;
Die-control version 10 accepts the expanded typed quantity grammar; it preserves typed actor references, Poison resources in conditions and the Shiv resource and public Scry holding-zone location predicates alongside the
expanded fixed actor-binding grammar.
Combat-action version 5 includes chosen X payments in nested plays, preserving token use, excess-Shiv, Scry subset and enemy/row choices;
base card-play actions use version 2, requiring an explicit nullable `x_energy` field.
State version 50 includes X-cost definitions and captured X play quantities;
it preserves event actor/target references and captured recipients from version 49;
it preserves area Poison and its explicit scarce-allocation convention from version 48;
it preserves explicit event-actor role filters from version 47;
it preserves the shared Poison pool and derived end-turn HP-loss ability from version 46;
it preserves explicit typed per-use Shiv damage bonuses from version 45;
it preserves explicit hit kinds and passive bonus scopes from version 44;
it preserves capped player Shiv pools, typed token rules and pending excess decisions from version 43;
it preserves scoped non-card Attack bodies and their resumable finish boundaries from version 42;
it preserves typed card-play budget rules and active zero-allowance instances from version 41;
it preserves explicit Power application replacement policy from version 40;
it preserves replacement play directly from Scry holding before any physical discard from version 39;
it preserves optional immediate Scry-discard rules, public holding copies and scoped Scry finish boundaries from version 38;
it preserves scoped free-play rules and explicit card-finish continuations from version 37;
it preserves explicit before-draw trigger timing from version 36;
it preserves Scry rules, pending revealed-window choices, Scry facts and discard reasons from version 35;
it preserves strict Power card-play restriction and end-turn expiry flags from version 34;
it preserves public per-copy Retain grants and their typed rule/condition grammar from version 33;
it preserves passive conditional hit-bonus definitions on Powers from version 32;
it preserves explicit typed Power stack maxima from version 31;
it includes scoped chosen-enemy decisions and their printed continuations from version 30;
it includes shared row/all-enemy selectors in effects and hit groups from version 29;
it preserves complete public enemy row assignments and an optional shared Boss from version 28;
it includes player stances, shared transition facts and stance-change counts,
shared die-availability guards and filtered public-zone card-count snapshots,
explicit draw-control rules and their reset boundary,
one-shot deferred abilities and their monotonic IDs,
other-hand trait requirements in card definitions,
trait-filtered automatic transfers, typed zero-floored
subtraction, explicit selected-copy ordering,
scoped selection counts and post-selection effects,
automatic public-zone bulk transfers and scoped quantity snapshots in nested rules,
explicit batch-selection timing and discard-action counts,
combat HP-loss history, turn counters and known draw-top prefixes alongside
filtered chosen-card continuations and their private
catalog snapshots, alongside stacked Powers and reactions
with physical-copy filters, actor bindings,
statuses, die controls and per-copy retention. Earlier schemas are
explicitly rejected. Keys are sorted recursively, ordered lists stay ordered, and
integer quantities/RNG states remain exact JSON integers. Consumers must use
an integer-safe parser (not JavaScript Number for 64-bit RNG state).

Full-state payloads contain actors, physical-copy zones and private RNG state.
They are for trusted workers and replay harnesses only. Model observations
still come from `State.observe/1`. Rule payloads contain the same mechanics
tree the interpreter exposes: typed quantities, conditions, nested sequences,
repetition and effect targets. No Python or Java runtime is invoked by Elixir.

Decoding uses fixed enum and operation whitelists, exact field checking, typed
constructors and resource/zone validation. No input string is converted to an
arbitrary atom or executed as code. Unknown schema versions are rejected.
Tests round-trip state and nested rules, reject missing semantic fields or
inconsistent units, and execute serialized inputs in independent tasks.

The schema covers only the currently implemented core. Full card definitions,
statuses, actions, phases, pending choices, run state, knowledge state and
network-worker orchestration follow their mechanic ports. Version changes will
be explicit; do not silently drop new fields. This codec is not a complete
replay runner or an untrusted network-service boundary.
