# Disarm

Module: `Spire.Content.BoardGame.Cards.Disarm`. Uncommon Ironclad Skill,
cost 1, apply 2 Weak (3 upgraded) to a chosen living enemy, then Exhaust.
This applies Weak rather than reducing Strength. It uses the shared typed
debuff effect and ordinary Exhaust cleanup with no card-specific resolver.

Python `cards/disarm.py`, inspected Java `BGRed/BGDisarm.java`, and imported
English localization at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on
cost, Weak amounts, upgrade and Exhaust. Java explicitly applies `BGWeakPower`;
its constructor and stack method cap Weak at 3. Official rulebook v2.30 p.24
supplies that cap and the once-per-action consumption rule for multi-hit
attacks. Independent printed-card verification remains pending.

64 actual Python plays vary both versions, initial target Weak 0/1/2/3,
player Block, draw restrictions and two seeds. The standard harness compares
resources, HP, physical piles, RNG, previews, definition exchange and mechanics
under renaming. Focused tests play Feel No Pain before Disarm, resolve the
cleanup-triggered Block gain, then execute three two-hit enemy actions. Weak
reduces every hit while losing one token per action; the upgrade protects one
additional action. The player's Weak and enemy's Vulnerable remain unchanged
because Disarm is a Skill. Further checks reject defeated/friendly targets and
verify payment/Exhaust even when the target is already at the Weak cap.
Unported immunities and modifiers remain outside coverage. These are behavior
checks, not learned-transfer evidence.
