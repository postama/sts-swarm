# Bonuses filtered by the played card

`Spire.CardBonus` combines a `CardFilter` with a typed damage or Block amount.
Powers hold a list of these policies. Stack-bound amounts stay separate from
card definitions and do not dispatch on names or keys. Starter tags distinguish
starter Strikes/Defends (including upgrades) from other cards containing Strike.

Beginning a physical card play captures only immutable card traits. Ordinary
Attack hit quantities gain a live `card_bonus` resource expression; printed
card Block quantities use the corresponding typed Block expression, including
ordinary Dexterity/card Block bonuses. Bonuses are evaluated by the same path
as execution and preview, before Weak/Vulnerable hit modifiers or the Block cap.
An effect that changes a Power during the printed sequence affects later hits.
Nested physical autoplay captures its own traits. Virtual Attacks and Shiv
tokens do not inherit the parent card's scoped damage policy.

This ports Python's `GAIN_CARD_DAMAGE_BONUS` and `GAIN_CARD_BLOCK_BONUS` tag
effects for Apotheosis and Conjure Blade. The imported text confirms starter
scope. Official v2.30 pp.14/24 supplies shared modifier rules and the Block cap;
fresh printed-card numerical verification remains pending. The parameterized
`scoped_card_fixtures` in `scripts/port_hit_bonus_fixtures.py` accepts actual
Power definitions and verifies generic two-hit/two-grant cards. Its 960 default
cases cover stacks, tags, non-starter Strike exclusion, modifiers, Dexterity,
Block absorption, cap corrections and deterministic previews. Native tests
cover live installation/removal and nested play scope. Codec development
versions remain unchanged.
