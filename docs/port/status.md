# Ordinary Strength, Weak and Vulnerable resources

Authority: official rulebook v2.30 p.24 entries cap ordinary Strength at eight
and Weak/Vulnerable at three. The same base operations serve player and enemy
participants. Gains report actual changes; removals floor at zero, and clearing
composes removal with a typed resource read. Units remain distinct rather than
being opaque token IDs. Actual debuff applications emit a shared count event.

`scripts.port_status_fixtures` compares 72 Python `_resolve` cases for ordinary
gains across both roles, resource bounds and large amounts.
Additional tests verify Strength removal, partial/complete debuff removal, zero-gain suppression,
actual-token-scaled reactions, state/rule round-trips and preview consistency.

This note covers status storage and base arithmetic. [Hit modifiers and token
consumption](hits.md) have separate evidence. Power-definition synchronization, immunity,
finite shared token supplies, uncapped Strength exceptions and timed/temporary
Strength remain unported. Actor validation currently enforces ordinary caps;
it must be extended explicitly for verified exceptional mechanics.

State schema version 4 introduced the three resources. See [serialization](serialization.md)
for the current version; old versions are rejected instead of silently defaulting gameplay state.
