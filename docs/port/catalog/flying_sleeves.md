# Flying Sleeves

Module: `Spire.Content.BoardGame.Cards.FlyingSleeves`. Common Watcher Attack,
cost 1, Retain. Deal two 1-damage hits (three upgraded) to one enemy, then
discard. Retain does not add damage; the upgrade increases hit count rather
than the magnitude of each hit. One shared hit group preserves these distinctions.

Python `cards/flying_sleeves.py` and inspected Java `BGPurple/BGFlyingSleeves.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, damage, Retain,
upgrade and metadata. Java queues a third DamageAction only after upgrade.
Independent printed-card checks remain pending. Shared Retain and multi-hit
rules follow rulebook v2.30 pp.12/14/18/24.

96 actual Python plays compare both versions across Strength, Weak, Vulnerable,
enemy Block and two seeds. The standard harness verifies resources, piles, RNG,
preview/execution equality, definition exchange and mechanics under renaming.
A full turn transition Retains the copy before playing its complete hit group:
both statuses apply across the group and lose only one token. Absorption and
HP loss remain distinct. A separate Sands of Time sequence verifies that Flying
Sleeves' Retain trait contributes before it is played despite having no last-turn
memory. Its later hit count remains distinct from Sands' scalar damage.
Copy/replay and unported modifiers remain outside coverage; no learned
understanding is claimed from these correctness checks.
