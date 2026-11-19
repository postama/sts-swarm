# Dash

Module: `Spire.Content.BoardGame.Cards.Dash`. Uncommon Silent Attack, cost 2.
Deal 2 damage, then gain 2 Block; both values are 3 when upgraded. The hit uses
ordinary Strength and Weak/Vulnerable rules, while the later Block gain is a
separate effect. Python `cards/dash.py` and inspected Java
`cards/BGGreen/BGDash.java` pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on ordering, values, cost and
upgrade; Java confirms rarity and character. Independent printed-card checks
remain pending.

The basic-card harness records 96 nonlethal Python plays covering both
variants, Strength 0/2, Weak 0/1, Vulnerable 0/1/3, enemy Block 0/3 and two seeds.
Tests compare exact resources, status consumption, piles, RNG, previews,
definition exchange and renaming invariance.

Separate fixtures retain Python's Block gain after killing the last enemy.
Elixir follows immediate combat victory (rulebook v2.30 p.13) and skips the
later Block effect. Tests distinguish that case from killing one enemy while
another survives, where the program continues, and a nonlethal hit. The latter
cases start at 19 Block and reach the official cap of 20 (p.24). Cleanup still
places Dash in discard in every case. This documents an intentional terminal
boundary correction rather than claiming raw parity for the lethal case.

On-hit damage retaliation and other unported Powers remain part of their own
mechanic ports and the final interaction audit; this entry does not claim
those interactions are already implemented.
