# Selection counts and one-time effects

`ChooseCards` retains its per-selected-copy `body` and adds an explicit
`after_selection` program, empty by default. After every selected body finishes,
this program executes once, before the surrounding continuation and played-card
cleanup. A simultaneous transfer still moves all chosen copies and records one
event window before this one-time program begins.

`Quantity.selection_count()` is a typed count of the selected copies, including
zero. It is available in the selected bodies and the one-time program. The
quantity remains structural in definitions and becomes a literal when the
choice resolves. This supports discarding any number of cards and then gaining
that much Energy without reading a turn-wide counter or rewarding each discard
in a separate action.

Selecting no cards still executes `after_selection` once. If there are no
candidates and the choice is automatically skipped, the same program runs with
count zero. This matters when an upgrade adds a fixed bonus independent of the
number discarded. Existing choices default to an empty one-time program.

Nested choices own their body and one-time count scopes; their input bounds
may read the enclosing count. Outer continuations already contain bound
literals, so an inner choice cannot overwrite them. Saved counts survive
serialized pending choices, including additional choices in `after_selection`.
An unbound count or a serialized unit mismatch fails explicitly.

Tests verify zero/one/two selected copies, one reward invocation, empty-source
behavior, exact previews, nested scope and serialized continuation behavior,
plus strict required-field checks. Card-specific sources and interactions are
documented with each catalog port. This shared capability does not establish
learned understanding of the relationship.
