# Skewer

`Spire.Content.BoardGame.Cards.Skewer` registers uncommon Silent X-cost Attacks
`BGSkewer` and `BGSkewer+`. The base deals one damage per hit, X+1 times; the
upgrade deals two damage per hit, X times. Both use one chosen enemy and one
ordinary hit group. Strength/stance bonuses and Weak/Vulnerable apply to every
hit, with status consumption once after the whole group. Full chosen X is paid
even if the target dies before all hits can occur. Cleanup discards the card.

The definition composes explicit X cost, captured Energy converted to a count,
a base-only count bonus and ordinary typed hit damage. At X zero, the base has
one hit; the upgrade declares an Attack with zero hits. The latter consumes
Weak/target Vulnerable and records an Attack, but emits no fake hit/HP-loss
events and cannot trigger Envenom. This reuses the shared zero-count hit rule.

Python `cards/skewer.py`, pinned `cards/BGGreen/BGSkewer.java` and
`actions/BGSkewerAction.java` at `6001b5c26cca103085d9cf36eb44b5f405c52cb9`
support the differing damage/repeat upgrade and zero-hit status path. The
action uses `WEAKVULN_ZEROHITS` when no hits occur. Official rulebook v2.30
pp.7/14/24 supports chosen X and per-Attack status consumption; fresh printed
card verification remains pending. X-effect bonuses, Miracles, cost overrides
and copied X plays remain separate shared-mechanic work.

`scripts.port_skewer_fixtures` executes 96 Python scenarios and all 352 legal
payments across both versions, Energy zero/two/six, modifier/cancellation cases,
Wrath, Block and seeds. Tests compare legal actions, per-hit count, HP, Block,
Weak/Vulnerable, payment, discard and RNG with exact previews and worker exchange.
Native tests distinguish zero base/upgraded hit reactions while preserving one
Attack fact, and verify early target death does not redirect remaining hits or
refund Energy. Renaming preserves mechanics. These correctness checks do not
establish learned transfer or full-port completion.
