# Windmill Strike

Module: `Spire.Content.BoardGame.Cards.WindmillStrike`. Uncommon Watcher Attack,
cost 2, Retain, and a Strike trait. Base hit 2; add 3 damage (5 upgraded) if the
physical copy was Retained last turn. Discard normally. The definition composes
the existing played-copy Retain snapshot, conditional typed damage and one hit.

Python `cards/windmill_strike.py`, inspected Java `BGPurple/BGWindmillStrike.java`
and imported English localization at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on ordinary-play cost, damage,
Retain condition, upgrade and Strike trait. Java records a Play Twice TODO;
Python specifies the bonus for each play of a retained physical card. Copy/
replay mechanics remain unported and must preserve that requirement in the
final interaction audit. Independent printed-card checks remain pending.
Rulebook v2.30 pp.12/18/24 supplies played-card exclusion, memory loss when a
Retained card leaves hand, and ordinary hit modifiers.

128 actual Python plays vary fresh/Retained state, both definitions, Strength,
Weak, Vulnerable, enemy Block and two seeds. Tests compare resources, HP, piles,
RNG, memory cleanup, previews and serialization. A combat sequence uses Warcry
to topdeck one copy while another Retains through the turn boundary, proving
that only the old hand copy receives memory. A separate sequence plays two
physical copies and returns the first from discard: the returned copy's next
ordinary play receives no retained bonus. Identity changes do not affect the
mechanics representation. Unported modifiers, copy/replay behavior and printed
verification remain outside current coverage; no learned transfer is claimed.
