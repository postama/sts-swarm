# Miracle tokens and card payment

Authority: official rulebook v2.30 p.17 (Watcher) specifies a five-token cap,
one token for one Energy, and direct card payment beyond the six-Energy limit.
The shared resource belongs to each player, independent of character. The
starting Watcher ability is outside this card/Power mechanic commit; no Relic
catalog has been started.

`Actor.miracles` stores zero to five tokens. Typed gain and spend effects keep
counts distinct from Energy; only `CardCost.pay/3` can pay a card's shortfall
with tokens. It spends ordinary Energy first, then tokens without temporarily
putting more than six Energy on the track. Fixed affordability and every chosen
X value use the combined available amount. Ordinary Energy loss/payment effects
still cannot consume tokens. Token use spends one even at the Energy cap,
matching Python's explicit `UseMiracle` action. The combat action currently uses
the same play-phase decision window as Python; interpretation of the printed
"any time" outside that window remains unverified.

`State.observe/1` exposes the stored count, capacity and conversion quantities;
the same rule trees and payment consequences drive execution and previews.
Strict worker exchange includes the resource, typed operations, combined-X
payment rule and explicit token-use action without a schema-number change.

`scripts.port_resource_fixtures` is a parameterized resource/payment harness.
Its Miracle fixtures cover 48 gains, 80 fixed/X affordability scenarios with all
legal payment outcomes, and nine explicit-use cases. Tests cover direct gains,
manual card gains, free autoplay, previews, strict exchange, invalid storage,
independent input states and turn-reset persistence.

## Surplus gains

All sources use the same capped token gain. Excess Miracles are ignored under
the rulebook v2.30 token-supply FAQ on p. 18. The frozen Python implementation
converted manual-card surplus into Energy. Fixtures record its Energy result
alongside the expected capped outcome where the behaviors differ.
