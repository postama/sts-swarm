# Malaise

`Spire.Content.BoardGame.Cards.Malaise` registers `BGMalaise` and `BGMalaise+`,
rare Silent X-cost Skills that Exhaust. Select a living enemy and an affordable
X, apply X Weak, then X Poison to that enemy. The upgrade adds one to both
amounts. Zero is legal: the base adds neither token but still Exhausts; the
upgrade attempts one of each. Ordinary Weak and shared Poison caps apply.

The definition combines the shared explicit X cost, captured typed Energy
quantity, an upgrade bonus, unit conversions and ordered atomic effects. There
is no card-specific resolver. Display-name changes preserve mechanics; exact
previews and model-facing consequences use ordinary execution.

Python `cards/malaise.py`, pinned `cards/BGGreen/BGMalaise.java` and
`actions/BGMalaiseAction.java` at `6001b5c26cca103085d9cf36eb44b5f405c52cb9`
support X, upgrade bonus, both debuffs and Exhaust. The Java action's queue
insertion applies Weak before Poison; Elixir preserves Python's explicit order.
The official rulebook v2.30 p.7 supports chosen X including zero. Fresh printed
card verification remains pending. X-effect bonuses, Miracles, overridden costs
and copied X plays remain shared-mechanic gaps, not supported catalog claims.

`scripts.port_malaise_fixtures` executes 48 actual Python scenarios and all 352
legal X/target outcomes: both versions, Energy zero/two/six, two enemy targets,
initial Weak zero/three, shared Poison zero/29 and seeds. Tests compare legal
action sets, payment, per-enemy Weak/Poison/HP, Exhaust, RNG and effect order,
with previews and worker-state exchange. Native zero-X cases cross full/empty
token caps and verify physical Exhaust before Distraction/Feel No Pain resolve.
Only actual new tokens reserve Distraction, once even when both types are added.
These are correctness comparisons, not evidence of learned transfer or full-port
completion.
