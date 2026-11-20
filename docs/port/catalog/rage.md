# Rage

Module: `Spire.Content.BoardGame.Cards.Rage`. Uncommon Ironclad Skill,
cost 1 (0 upgraded). Gain 1 Block separately for each physical Attack in hand
at resolution. Discard normally. It grants no continuing ability for later
Attacks and does not use the video-game Rage Power.

Python `cards/rage.py`, inspected Java `BGRed/BGRage.java` and
`actions/BGRageAction.java`, and imported English localization at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on Attack-kind filtering,
separate grants, cost and upgrade. Java collects all matching cards before
queueing individual GainBlockActions. Independent printed-card verification
remains pending. Rulebook v2.30 p.24 supplies the ordinary player cap of 20;
Python's grants currently exceed that cap.

The definition composes a public-hand Attack-count snapshot, counted repetition
and ordinary Block gain. A single gain equal to the count would erase the
individual Block-gain events. No new engine primitive or entity dispatch is added.

96 actual Python plays vary Attack counts 0/1/3/5, mixed non-Attack kinds,
starting Block 0/18/20 and two seeds. Fixtures preserve raw Python Block and
classify cap corrections. Tests compare resources, piles, RNG, previews and
definition/state exchange. They count separate gain consequences and use a
synthetic Block-gain observer to verify one reaction for each positive actual
gain, including suppression at the cap. An additional sequence plays Rage,
Twin Strike, upgraded Rage and Body Slam: the second Rage counts fewer Attacks,
and Body Slam uses the accumulated Block. Names do not affect mechanics.
Dexterity and other passive modifiers remain unported; future work must preserve
their per-grant application. No learned transfer is established by these tests.
