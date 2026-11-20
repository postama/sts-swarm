# Tranquility

Module: `Spire.Content.BoardGame.Cards.Tranquility`. Common Watcher Skill,
cost 1 (0 upgraded), Retain, enter Calm, Exhaust. Already being in Calm ignores
only the stance entry; payment and Exhaust still occur. The definition reuses
the shared stance transition and ordinary card lifecycle.

Python `cards/tranquility.py` and inspected Java `BGPurple/BGTranquility.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on costs, upgrade, Calm,
Retain, Exhaust and metadata. Java delegates to external `ChangeStanceAction`;
that implementation was not inspected. Shared stance behavior is authoritative
from rulebook v2.30 p.17, with timing and memory rules on pp.12/18. Independent
printed-card verification remains pending.

72 actual Python cases cover all stances, Energy 0/1/6, fresh/Retained copies,
both variants and two seeds. Tests compare legal actions and rejected plays,
stance change counts, payment, zones, memory, RNG, previews and serialization.
An interaction sequence plays Feel No Pain and Dark Embrace, then two copies:
only the first changes stance, but both Exhaust and generate the Powers'
Block/draw reactions. Re-entering Calm grants no exit Energy. A combat test
Retains the card through one Wrath penalty, plays it next turn and verifies
that Calm avoids the following penalty. Renaming preserves mechanics.
Copy/replay, passive modifiers and end-of-combat cleanup remain outside coverage;
no learned transfer is claimed.
