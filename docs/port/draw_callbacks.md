# Mandatory draw callbacks

`Card.on_draw` describes immediate source-copy work, distinct from selectable
`card_drawn` abilities. Imported `BoardGame:BGVoidCard` explicitly requires an
immediate Energy payment to Exhaust the card when able; Python `_draw` executes
its `on_draw_effects` before recording the draw event and before drawing the
next card. This is a mandatory printed exception to ordinary deferred abilities,
not a change to existing draw-triggered Powers.

The shared draw resolver binds the owner and physical source copy, runs the
callback through `Program`, then records the draw event. Its result preserves
all drawn copies, including those immediately returned to supply, and includes
the callback's exact resource/movement consequences. Ordinary Exhaust abilities
remain queued for later resolution. A callback can use deterministic owner
resource effects, source-copy transfers, sequences, and conditionals. Nested
draws, random operations, selectable targets and suspension are rejected rather
than silently losing continuations. This bounded callback vocabulary covers the
current mandatory payment without introducing entity dispatch or scripting.

Callbacks apply to known prefixes during preview; hidden cards and shuffled
results remain chance boundaries. Draw locks invoke no callbacks, and a callback
that ends combat prevents further draws. Catalog-backed Program execution and
preview pass definitions into the same draw path. Low-level draw/Resolver calls
must supply a catalog to use content callbacks, just as content-sensitive
movement requires a catalog for supply destinations.

The parameterized intrinsic fixture generator supplies 96 Python cases using
two payment thresholds, limited Energy, multiple Status copies, draw locks,
partial draws and reshuffles. Native coverage checks event ordering, hidden
prefix preview, worker exchange, display-name independence and immediate defeat.
Fresh printed-card verification of the Void/Slimed reference variant remains
pending; the imported text and Python define this variant's starting behavior.

## Shuffle abilities and mandatory payment

The general p.12 rule (see `reactions.md`) finishes printed card text before
abilities triggered by that card. A Thousand Cuts therefore remains deferred
until that card's draw and other text finish; Void's explicit immediate-payment
text is handled inside the draw. This intentionally differs from Python's
pending-target pause described in `known_gameplay_gaps.json`, where a shuffle
row choice precedes the next draw and its Void callback. The existing Battle
Trance/Thousand Cuts test and the new Scrawl/Void/Thousand Cuts test apply the
general written timing rule plus Void's explicit exception. Physical-card or
applicable official clarification establishing a different shuffle exception
would take precedence; fresh card-specific verification remains pending.
