# Card history and cost identity

Card definitions expose both their effective `cost` expression and a distinct
`printed_cost`. Fixed literal and X definitions infer their printed value;
dynamic cost definitions can provide an explicit fixed/X value. Blood for Blood
and Masterful Stab carry their Python base costs of three and zero while their
effective cost expressions still depend on combat HP-loss history. A generic
dynamic probe can leave printed metadata unknown (`nil`) rather than invent a
base cost. Every currently registered board-game definition has known metadata.

Printed values are typed Energy quantities or an unwaived X-cost structure.
Waivers, Retain discounts, current resources and card payment do not rewrite
them. Mechanics and worker exchange preserve both meanings without changing
Codec development schema versions. Shared parameterized source fixtures read
the actual Python definitions for both variants of conditional, fixed and X
examples. Native tests also exercise conditional changes and a live free-card
Power while retaining the printed values.

## Clarified Doppelganger cost match

Python's `_last_copyable_card_at_cost` compares the historical definition's
base `cost` field directly. Thus Blood for Blood matches three even after HP
loss makes its own cost ability reduce it to one. Official v2.30 p.18 says a
card's own cost-changing ability can still apply in discard. The imported
Doppelganger text refers to Energy cost without explicitly resolving that
distinction. The user clarified that the copied card uses what it would cost
the copying player to play it: Blood for Blood therefore uses the Silent's own
HP-loss history. Native lookup must evaluate the copy's current cost rules in
that player's context, rather than always match Python's printed three. This
resolves the policy. `HistoryCopy` now selects and plays the immutable historical
definition using current copier-context costs, including applicable live Power
modifiers. Held-card discounts belonging to the original physical card do not
transfer. Symbolic X stays X and does not match a fixed numeric lookup.

The shared generator retains 64 raw Python transitions alongside explicitly
corrected transitions for both Blood for Blood and Masterful Stab variants,
with and without copier HP loss, all fixed costs zero through three, and two
seeds. Native tests check those transitions and reuse the existing 108 copy
fixtures through history lookup. Cross-player source ownership, live FreeAttack,
FreeCard consumption by the requesting card, inherited X through Burst, nested
choices, nonphysical sources, and worker exchange have focused coverage.

## Doppelganger

Both variants compose X payment, a chosen-X history-match play condition, and
`HistoryCopy`. Base Exhausts; the upgrade discards normally. The play condition
projects consumption of the requesting card's one-use cost rules so eligibility
and body lookup agree. Applicable Attack waivers remain available to the copied
Attack; a general waiver consumed by Doppelganger does not remain available.

The parameterized copy generator accepts actual parent cards. Its 216
Doppelganger cases cover both variants, rejected matches, each source eligibility
trait, copy effects and original zones, modifiers, Energy/Miracles, draw and
controlled RNG. Native entity tests add the user's copying-player Blood for
Blood ruling with independent original/copier HP-loss states and a copied Third
Eye choice before parent cleanup. The existing virtual Exhaust/FNP question
remains qualified in [card copies](card_copies.md). Real Shiv token history is connected below with an explicitly provisional
source modifier convention.

## Card-play history

`CardHistory` captures the immutable original definition when `CardPlay.begin`
starts a physical or transient play. A typed body-entry rule records that
snapshot in a global chronological list for the current board-game player
turn before resolving its text. Copies enter before the delayed original body. This retains
the definition even if the current catalog copy upgrades before a suspended
play finishes. Costs, bodies, traits and copy eligibility remain structured
data; the history ID only identifies a record. Transient copies keep their
noncopyable flags and finish before the physical original in a multiplier.
The recorder also accepts an explicit nonphysical definition for future virtual
history sources, including the Shiv token hook described below.

Active snapshots are private worker data. Public history exposes
the full mechanics, owner and source-copy reference, without RNG. The shared
turn reset clears history while retaining deterministic monotonic
IDs, and refuses an unfinished active play. Worker validation checks snapshot
ownership, normalized definitions, chronological unique IDs and the counter.
No Codec development schema versions were changed.

The shared Python generator's 96 actual `PlayCard` scenarios compare completed
simple Attack/Skill/Power/X definitions in all orders with copyable/replayable
variations and a history-only exception. It retains source printed-cost query
results separately from the native copier-context policy clarified by the user. Native scenarios also
verify a suspended play whose current physical definition upgrades, copy-before-
original history, global two-player ordering, hidden active snapshots, turn
reset, worker round trips and malformed records.

The source records initial effects before pending nested choices finish. Actual
Just Lucky (die one) -> Scry-discard Weave records Just Lucky then Weave; a
subsequent zero-cost history lookup must select Weave. Native body-entry history
preserves that order across suspended choices, rather than reversing it through
lifecycle completion. Cleanup and completed-card event counters retain their
separate timing. The worker snapshot records whether body entry already ran,
preventing duplicate recording when resolution resumes. If victory skips a
reserved original body, cleanup removes its snapshot without inventing a play.

```sh
python -m scripts.port_card_policy_fixtures --copy-cards doppelganger --output elixir/test/fixtures/doppelganger.json
python -m scripts.port_card_policy_fixtures --printed-costs blood_for_blood masterful_stab strike_red skewer --output elixir/test/fixtures/printed_costs.json
python -m scripts.port_card_policy_fixtures --history-cost-cards blood_for_blood masterful_stab --output elixir/test/fixtures/history_costs.json
python -m scripts.port_card_policy_fixtures --history --output elixir/test/fixtures/card_history.json
```

## Shiv reference definitions

The inventory's base/upgraded `ShivSurrogate` entries are source debug/reference
definitions, as their imported text explicitly says. Registration preserves
those templates and their history-only copy exception; it does not add physical
Shivs to a reward deck or a way to upgrade the token resource. Ninety-six actual
source debug-card plays verify the templates, and native tests select an
explicit nonphysical surrogate definition through actual Doppelganger. A tagged
physical debug card remains an ordinary hit and does not receive Accuracy.

The real token-history hook is now connected; the original-boost versus
copying-player-modifier question remains unresolved. Python's `_use_shiv` records a definition whose base
damage already includes Accuracy and per-use bonus. That copied damage policy
has been raised for clarification; it is not independently verified by the
written token/copy rules.

Real stored and excess Shiv uses now record one nonphysical immutable definition
before their Attack. Skipped excess tokens add no history. These definitions
retain the history-only exception, fixed zero cost and ordinary copied hit body.
The shared constructor also builds the registered source reference templates;
there is no card-ID dispatch. The real token remains a non-card Attack, spends
no card-play budget and emits no card-play fact.

**Provisional source convention, raised for clarification:** Python folds
Accuracy and per-use bonuses into the recorded base damage. Native construction
preserves that convention pending clarification, snapshotting only token-specific
passive hit bonuses and the explicit per-use bonus. Strength, Weak, Vulnerable,
stance and global all-hit bonuses are not frozen. A later copy uses its own
player's live ordinary hit modifiers and does not apply Accuracy a second time.
The model mechanics expose the template and additional snapshot scope; history
observations expose the resulting typed immutable definition.

The source also executes a copied Shiv surrogate through its ordinary transient
card-copy lifecycle, which counts that copy as a card even though the original
token is not a card. Native history copies currently preserve that convention.
The written token-versus-copy-card distinction does not independently establish
this edge-case count; it remains a qualified source behavior, alongside virtual
Exhaust cleanup in [card copies](card_copies.md). These conventions are not
claimed as independently verified printed rules.

The shared per-use Shiv generator accepts named history-copy parent cards. Its
192 real Shiv -> Doppelganger/base-upgrade scenarios compare original boosted
history damage and final HP, Block, statuses, Energy, stored tokens, card/Attack
counters and RNG across bonuses, Accuracy, stances and hit modifiers. Native
coverage additionally checks cross-player Strength and frozen-source scope,
overflow use/skip, turn reset, preview equality and worker exchange. A token
inside another card follows native card-body history entry order, rather than
Python's delayed parent-history append; nested play ordering is described above.

```sh
python -m scripts.port_shiv_use_bonus_fixtures --history-copy-cards doppelganger --output elixir/test/fixtures/shiv_history_copy.json
```
