# Scoped passive hit bonuses

Hit groups now declare `kind: :ordinary` or `kind: :shiv_token`. Passive
`HitBonus` definitions declare `applies_to: :all_hits` or `:shiv_token`.
The same `:shiv_token` concept links a token Attack to its applicable modifier.
Existing hit groups and passive bonuses default to ordinary and all hits,
respectively. Display names, card tags and Power IDs do not select either rule.

Stored and overflow Shiv uses declare token hits. `Power.hit_bonus/3` evaluates
the owner's applicable live modifiers, binding their owner and stack count and
evaluating the ordinary structured conditions. The shared hit resolver adds
their sum once, together with Strength and stance bonuses, before ordinary
Weak/Vulnerable arithmetic. Group entry snapshots still apply; statuses are
consumed through the existing hit-group path. Hit consequences expose the kind
and actual combined Power bonus used by execution.

This avoids storing a second mutable Shiv-damage total alongside the Power
instances. Application, stacking, caps, removal, conditions and owner isolation
continue to use ordinary Power state. Raw damage outside hit groups receives no
passive hit bonus. An ordinary card or non-card Attack receives only all-hit
bonuses, even when its physical card has a Shiv tag. Future potion attacks can
therefore reuse the non-card Attack lifecycle without inheriting token-only
bonuses.

## Evidence and limits

The [official rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf),
printed pages 17 and 24, supplies the shared token Attack and modifier rules.
It does not independently verify Accuracy's printed card. Pinned secondary
sources at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` are
`powers/BGAccuracyPower.java` and `actions/BGUseShivAction.java`: Accuracy stacks
additively, and the use action adds its amount only for real Shiv tokens,
explicitly excluding its potion surrogate path. Python's Accuracy Power and
`_use_shiv` provide an executable reference for the token bonus.

`scripts.port_shiv_bonus_fixtures` applies the actual Python Accuracy Power,
then uses a stored Shiv, plays an ordinary one-damage Attack, and uses another
Shiv. The 144 sequences cover 432 outcomes across stack counts, stances, Weak,
Vulnerable, Block and seeds with Strength present. The Elixir primitive tests
compare HP, Block, statuses, effective bonuses, stored tokens, Attack/card
counters, Energy, piles and RNG, alongside exact previews and worker state
round trips. These are shared modifier comparisons. The
[registered Accuracy Power](catalog/accuracy_power.md) has separate entity tests;
the [playable card](catalog/accuracy_card.md) has separate lifecycle evidence.

Native tests cover combining global and scoped modifiers without duplication,
live caps/removal and owner scope, conditional stance eligibility, overflow
Attacks, ordinary surrogate-tagged physical cards, raw non-hit damage,
preservation through all binding paths, typed quantities and strict rejection
of missing or unknown hit kinds and scopes. Renaming a Power preserves its
mechanics tree. No learning or full potion/copy/replay support is claimed.
