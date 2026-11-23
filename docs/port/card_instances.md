# State-local card definitions

`State.card_instances` associates generated physical-copy IDs with immutable
card definitions. The shared Catalog remains unchanged. Runtime lookup uses
`Catalog.card!(catalog, state, copy)`, falling back to the static catalog only
when the copy has no local definition. Local IDs cannot shadow static copies
or overwrite another local instance.

`Catalog.instantiate` allocates a deterministic collision-free ID from a private
state counter without advancing gameplay RNG. `put_instance` supports explicit
IDs for trusted checkpoints. Registration validates the card definition but
does not place a card into a zone or implement copy-play/cleanup policy. This
is the prerequisite for generated copies; replay grants and virtual-copy
lifecycle remain separate work. It does not implement Daze acquisition or
decide what happens when a physical supply is empty.

Normal play, free play, costs, filtered quantities/choices, draw callbacks,
Scry callbacks, intrinsic abilities, Exhaust destinations and cleanup resolve
the definition through the same state-aware lookup. Trusted worker state
stores the definitions and allocation counter, including suspended choices.
Combat rejects collisions with its static catalog. Development schema versions
remain unchanged.

The private registry and allocator counter are omitted from State observations.
Combat projects mechanics only for visible card copies, as for static cards;
unknown draw definitions remain behind the existing chance boundary. Two
worlds can carry different local definitions without mutating one another or
the shared catalog. Definition keys do not dispatch behavior or replace the
structured card mechanics.

The existing parameterized queued-play helper runs all 384 actual Python queue
fixtures with an empty static catalog and entirely local definitions. Native
tests additionally cover deterministic collision skipping, immutable worlds,
target-choice worker exchange, mandatory Void callbacks, Weave's Scry autoplay,
filtered counts, Ethereal cleanup, visible Combat definitions and hidden draw
previews. These verify storage and existing execution paths; they do not claim
copy execution or learned transfer.
