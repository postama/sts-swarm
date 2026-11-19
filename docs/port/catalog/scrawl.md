# Scrawl

Module: `Spire.Content.BoardGame.Cards.Scrawl`. Rare Watcher Skill,
cost 1 (0 upgraded), draw exactly 5 cards, then Exhaust. The upgrade changes
cost only. This is the board-game reference's fixed draw, not a hand-size
target inferred from the video-game card.

Python `cards/scrawl.py` and inspected Java `cards/BGPurple/BGScrawl.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, draw count,
Exhaust and upgrade; Java confirms rarity and character. Independent printed
card checks remain pending. The definition uses ordinary draw and cleanup.

The basic-card harness captures 16 actual Python plays with short draw supply,
reshuffles, blocked/unblocked draws and two seeds, comparing resources, exact
piles, RNG, previews and definition exchange. Full-supply tests additionally
start with eight other held cards, check base affordability versus the free
upgrade at zero Energy, and verify five printed draws into the already large
hand before a sixth draw from Dark Embrace. Known draws yield exact previews.
This follows the p.12/p.18 timing and no-hand-limit rules in rulebook v2.30.
The interaction tests establish execution order, not Python callback parity,
stance-modifier coverage or learned generalization.
