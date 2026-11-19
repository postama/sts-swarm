# Twin Strike and upgrade

Module: `Spire.Content.BoardGame.Cards.TwinStrike`.
Common Ironclad Attack, cost 1. Base hits twice for 1 each; upgrade hits
twice for 2 each. Both hits share one target and one grouped Weak/Vulnerable
consumption. Strength applies to each hit. Contains-Strike metadata is explicit.

## Evidence

The official rulebook v2.30 p.14 shows the full base card and its multi-hit
example: against Vulnerable, the two 1-damage hits become two 2-damage hits,
then one Vulnerable token is removed. That rendered page was inspected during
this port. Page 7 also shows the common card's cost/banner. The
[official rulebook](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
is authoritative for this base behavior.

Python `cards/twin_strike.py` and pinned Java `cards/BGRed/BGTwinStrike.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` establish reference upgrade
damage and classification. Printed upgrade verification remains pending.

`scripts.port_basic_card_fixtures twin_strike` records 96 actual Python plays
across base/upgrade, Strength, Weak, Vulnerable, Block and two seeds. Tests
compare resources, ordered zones, RNG and previews, preserve typed mechanics
through serialization and remain invariant to display-key changes. A separate
focused test reproduces the official four-damage example directly.
Dedicated hit groups preserve per-hit consequences rather than replacing
the two hits with one summed hit. Broader reactive defenses/modifiers remain
separate ports; correctness tests do not establish learned understanding.
