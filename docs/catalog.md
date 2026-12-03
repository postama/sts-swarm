# Elixir catalog evidence

This record tracks rule sources, behavioral checks, and open rulings for the
Elixir simulator. Historical Python comparisons refer to the frozen baseline
at Git revision `6f3d9ce0`.

Registry membership records converted definitions, not complete rule verification.
Upgrades are explicit definitions and registered separately from their base.
Record routine provenance directly in this table without creating standalone
per-entity markdown files; write detailed notes only for intentional rule
corrections, non-obvious interactions, or unresolved ambiguities. Do not
consult Java mod source files; official written board-game rules and errata
are the authority, with Python and imported card text as starting references.

The starter/resource/row batches were checked against official
[rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
pp.14–16 and 24 for shared hit modifiers, chosen-row/Boss targeting, token
limits, and cleanup. This checks shared rules; per-entity printed-face
verification status and the verification session log are tracked in
[docs/printed-audit.md](printed-audit.md).

## Act I–III map setup

- Rulebook v2.30 pp. 3–5 and 9 list two map boards, show one Act I face, and
  specify a random Act I map, followed by board and token setup for each later
  Act. The boot starts at the bottom Encounter and follows printed paths upward
  to the Boss. The setup illustration shows fixed Encounter, Event, Treasure,
  Merchant, Campfire and Boss spaces, plus eight dark and seven light slots.
  [Official rulebook](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf#page=4)
- The base game has two Act I layouts on one double-sided board, with Acts II
  and III on the second board. All four faces were verified against physical
  retail boards (each with eight dark and seven light slots, starting at row 0
  Encounter and ending with four Campfires into the Boss at row 12 / 9 / 8) and
  are bundled in `Spire.Content.BoardGame.Maps.standard_layouts/0` (default for
  `Maps.generate/1`), while `Maps.generate/2` also accepts custom supplied
  layouts.
  [Retail board photographs](https://www.meeplemountain.com/reviews/slay-the-spire-the-board-game/)
- Rulebook p. 4 calls for shuffling the tokens face down, dealing each back to
  matching slots, then revealing the faces. The implementation uses eight dark
  tokens (three Encounters, three Elites, two Events) and seven light tokens
  (one Encounter, one Event, three Campfires, two Merchants). The rulebook does
  not tabulate the face-by-back inventory. These counts are corroborated by a
  retail component count and two replacement sets, with direct verification of
  the full face-by-back breakdown against publisher components still pending.
  [Retail component count](https://boardgamegeek.com/image/8229378/slay-the-spire-the-board-game),
  [face and back counts](https://3dgo.app/models/makerworld/1918423),
  [replacement face counts](https://www.customeeple.com/product/slay-the-spire-compatible-tokens-107tk/)
- Players can see every map token's placement and face from Act setup. When
  Act IV is unlocked (p. 22), the Burning Elite replaces one dark Encounter
  token until the Emerald Key is earned. Dealing every dark token and then
  choosing one uniformly from the dealt dark Encounters gives the same
  distribution as shuffling with the replacement already in the pool.
  [Official rulebook](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf#page=22)

## Catalog entries

| Entity | Base evidence | Upgrade evidence | Detail |
| --- | --- | --- | --- |
| Corpse Explosion | Python two-Energy Skill, two Poison and physical attachment; imported row damage/discard text; official v2.30 p.18 once-only FAQ; user clarified one physical combat-wide attachment | Three Poison and ten row damage instead of six; same cost | 128 named source scenarios plus real Burst, Poison defeat, Omniscience and Sadistic Nature between copied/original plays; discard timing corrected to the deferred ability window; marked-Boss row scope remains raised for clarification; fresh printed numbers pending; see physical attachments |
| Corpse Explosion Power | Python scaled non-Attack row damage when the marked enemy dies; imported row text and once-only FAQ; user clarified physical card remains attached through Omniscience cleanup | Runtime attachment stores six/ten typed damage | Derived immutable defeat ability, one physical marker shared by copies, terminal release and discard; source early-discard order retained beside correction; marked-Boss row scope currently follows Python's nominal row pending clarification |
| Shield/Spear Shield option — internal choice | Python unplayable Status and Facing selector one; imported text describes Shield's encounter penalties | No upgrade | Represented by the native Facing row decision in the enemy catalog. |
| Shield/Spear Spear option — internal choice | Python unplayable Status and Facing selector zero; imported text describes two Burn cards | No upgrade | Represented by the native Facing row decision in the enemy catalog. |
| Snecko Eye draw-two option | Python zero-cost unplayable Status with Draw two; imported Versatility text agrees; rarity metadata special from Python catalog | No upgrade | 72 source status-lifecycle cases and 432 explicit option-body cases with empty, one-card and three-card draw piles; parent cleanup correction retains raw source redraw; no Snecko Eye Relic lifecycle implemented (options) |
| Snecko Eye gain-Daze option | Python zero-cost unplayable Status adding one Daze to draw top; imported Recklessness text agrees; rarity metadata special from Python catalog | No upgrade | 72 source status-lifecycle cases and 432 option-body cases; existing physical supply copy moves to the caster's draw top without allocation; no Snecko Eye Relic lifecycle implemented; user clarified partial/empty gains: take available copies and continue (supply) |
| Shiv surrogate reference definitions | Python zero-cost one/two-damage debug Attacks, Exhaust, Shiv tag, copy prohibition and explicit history exception; imported text explicitly says tokens are not cards and cannot be upgraded; rarity corrected to special from Python rarity catalog (printed rarity pending) | Two-damage source debug template only; not a token-upgrade rule | 96 actual source debug plays, nonphysical-history Doppelganger selection and Accuracy scope tests; tokens remain the separate non-card resource lifecycle; real token history now connected and covered by 192 actual Shiv-to-Doppelganger scenarios; original boosted-history modifiers and copied-card counters remain qualified source conventions pending written clarification; Shiv history |
| Wild Strike | Python one-Energy three-damage Strike and one Daze; imported Hit/Daze icons; official v2.30 p.24 physical Daze and p.13 immediate victory; fresh printed numbers pending | Four damage, same cost/Daze | 96 actual named scenarios plus real Double Tap; typed Strike trait, own draw-top physical acquisition and immediate-victory correction; partial/empty supply follows the user clarification without blocking play or other effects (supply) |
| Power Through | Python one-Energy three Block and one Daze; imported “to any player” resolves Python's self-only approximation; official physical Daze rules; fresh printed numbers pending | Four Block, same cost/Daze | 96 actual solo scenarios plus separate recipient/caster Block-modifier and Daze ownership checks; native player choice, capped Block and serialized continuation; full multiplayer Combat lifecycle remains outside existing support; user-clarified partial/empty Daze gains verified |
| Immolate | Python two-Energy chosen-row five damage and two Dazes; imported row/Hit/two-Daze icons; official row/Boss, physical Daze and immediate victory rules; fresh printed numbers pending | Seven row damage, same cost/two Dazes | 96 actual named scenarios plus independent multi-row/Boss check; row resolution before distinct physical acquisitions, no post-victory Dazes; source early acquisition retained beside correction; user-clarified partial/empty Daze gains verified |
| Parasite | Python unplayable negative-cost Curse sentinel and two-HP permanent-removal penalty; native zero cost corrects X classification; imported text confirms penalty; fresh printed check pending | No upgrade | 72 actual source scenarios cover playability, draw, chosen Exhaust and turn-end cleanup without the removal penalty; typed HP-loss body preserved and checked independently of Block; permanent-deck metadata; Run removal execution explicitly excluded |
| Ascender's Bane | Python zero-cost unplayable Curse, Ethereal and permanent-removal prohibition; imported text; fresh printed check pending | No upgrade | 72 actual source scenarios compare playability, chosen Exhaust, draw and end-turn cleanup; generic trait/definition exchange preserves removal restriction without preventing combat Exhaust; permanent-deck metadata; Run acquisition/removal execution excluded |
| Doppelganger | Python X-cost copy of last eligible Attack/Skill; imported any-player history text; official v2.30 p.19 copy rules; user clarified copying-player current cost | Removes self-Exhaust | 216 actual parent scenarios plus cross-player Blood for Blood cost/HP history, nested Third Eye and worker exchange; typed history selector, copy targets and Power/X interactions covered by shared tests; Python printed-cost lookup intentionally corrected; native multiplayer history supported despite Python gap; Shiv surrogate history remains pending; fresh printed check pending; see history and cost identity |
| Omniscience | Python three-Energy Skill and imported Attack/Skill search, two free plays, final Exhaust then shuffle; official v2.30 pp.12/18/19 play/copy rules; fresh printed values pending | Two Energy, same effect and self-Exhaust | 432 actual source parent scenarios preserve raw early parent Exhaust and early shuffle alongside text-ordered native cleanup; nested enemy/Third Eye choices, actual Finesse draws before shuffle, child Exhaust reactions and final-victory cleanup; unplayable Skill search/skip remains source-qualified (audit); see searched free play and search knowledge |
| Blasphemy | Python two-Energy Skill with draw-pile Exhaust and a next-Attack triple grant; imported text places the grant first, preserved natively; official v2.30 p.19 copy rules; fresh printed values pending | Retain, same cost and Exhaust | 192 actual source zone/resource plays and 24 source follow-up sequences verify order, grant stacks, ordinary Skill exclusion, payment and physical cleanup; Daze returns to supply and Sentinel callbacks survive worker exchange; see batch transfers |
| Triple Attack Power | Python additive one-use Attack grants with end-turn clear; imported Blasphemy text and official p.19 separate free copies | Runtime stacked grants | Two copies before each original, one stack reserved per eligible Attack; shared 288 source grant scenarios and real Blasphemy/Strike sequences; conflicting multiplier precedence and copied Exhaust cleanup remain pending clarification under multiplication grants |
| Burst | Python one-Energy Skill granting the next Skill twice; imported copy prohibition; official v2.30 p.19 waiting multiplication effects correct Python's active-grant play gate; fresh printed values pending | Zero Energy, same noncopyable flag; imported upgrade text only repeats the play-twice prohibition | 16 actual source card plays and 24 parameterized follow-up sequences retain raw Python rejection beside the explicit correction; two physical Bursts, distinct Blind targets and Exhaust destination, no copying Burst and end-turn expiry; see multiplication grants |
| Burst Power | Python additive next-Skill grants with end-turn clear; imported card text; official p.19 separate free copies and one multiplier per card | Runtime stacked grants | Shared 288 source grant comparisons, Attack exclusion and one-stack consumption; per-copy Exhaust cleanup remains source-qualified pending clarification |
| Double Tap | Python one-Energy Skill, next Attack twice; imported next-Attack text; official v2.30 p.19 separate free copies; fresh printed values pending | Zero cost and retained Python non-replayable flag; deprecated imported restriction needs official clarification (audit) | Actual source card plays, stacked grants wait for separate Attacks, Skill exclusion, manual/free play, physical destinations and worker exchange; see multiplication grants |
| Double Attack Power | Python additive one-use Attack grants with end-turn clear; imported Double Tap text; official p.19 only one multiplier per card | Runtime stacked grants | Shared 288 actual-source grant comparisons plus real Double Tap/Strike sequences, end-turn expiry and free Havoc play; conflicting multiplier precedence and copied Exhaust cleanup remain source-qualified pending clarification |
| Feed | Python three-damage hit and defeat-conditioned Strength; imported kill text and user clarification that summoned enemies qualify; fresh printed values pending | Two Strength instead of one, same one-Energy cost | 1,536 source scenarios retain raw Python minion exclusion beside the corrected reward; Strength cap, Exhaust, later-Poison exclusion, follow-up Attack and nested Havoc final victory; see defeat bonuses; Monster phase transitions remain outside this task |
| Hand of Greed | Python four-damage hit and imported ten-Gold condition; official v2.30 hit modifiers; fresh printed values pending | Five bonus damage instead of three, same two-Energy cost | 384 shared resource scenarios cover 0/1/9/10/11/100 carried Gold, legality, payment, Block and status modifiers; live input, no Gold spending, turn reset, previews and worker exchange; see carried Gold |
| Mayhem Power | Python once-per-turn scaled sequential draw/play and imported clickable text; official v2.30 pp.12/18 play/skip rules; fresh printed check pending | Runtime stacked activations | 576 actual source activations, inter-card Envenom checkpoints, serialized continuation and shared manual/end-turn budget; automatic unused fallback remains the existing Python convention; see autoplay |
| Mayhem | Python two-Energy Power applying one stack; imported text; fresh printed values pending | One Energy, same stack grant | 16 actual card plays, additive physical Powers, end-turn fallback and next-round usage renewal |
| Havoc | Python one-Energy draw/free-play/Exhaust policy and imported explicit Power exception; official v2.30 pp.12/18 cleanup and Daze rules; fresh printed values pending | Zero cost, same effect | 384 actual source plays across drawn kinds, fixed/X costs, blocked/empty draws and reshuffles; target/Scry continuations keep parent playing and retain child Exhaust; Python Daze and early-parent-cleanup corrections; see autoplay |
| Flame Barrier | Python immediate Thorns damage and imported damage per hit in attackers' next actions; official v2.30 Block cap; fresh printed values pending | Four Block instead of three, same two-Energy cost | 1,536 actual plays across two rows/Boss, distinct hit counts, zero damage, defeated enemies, Block and modifiers; direct damage creates no Attack facts or Envenom, and victory completes physical discard; see intent queries |
| Dark Shackles | Python zero-cost Skill and imported Block per enemy intending to attack; official v2.30 Block cap; fresh printed values pending | Three Block per attacker instead of two | 384 source plays cover multiple/zero-damage hits, defeated enemies, Dexterity, cap, Exhaust and previews; each attacker grants Block separately and queues its own Juggernaut reaction; see intent queries |
| Establishment Power | Python retained-card reduction/deferred stacks and imported next-start timing; official v2.30 p.12 ability window; fresh printed check pending | Runtime stacked reduction | Typed per-copy grants at start of turn replace Python passive/deferred storage; 360 actual-Power cost/payment cases, next-turn timing and expiry; see card discounts |
| Establishment | Python one-Energy Power granting one stack; imported start-of-turn text; fresh printed values pending | Two stacks, same cost | Both variants, combined physical sources, no immediate discount, retained Protect payment, newly drawn exclusion and renewal across rounds |
| Retain Card Power (Well-Laid Plans) | Python inline `RetainCard` capacity and imported end-turn text; official v2.30 p.12 ability window; fresh printed check pending | Runtime stacked capacity | Shared source picker fixtures, innate/forced exclusions, Ethereal grants, optional subsets and retention memory; see card-choice conditions |
| Well-Laid Plans | Python one-Energy cost and one-stack grant; imported text; fresh printed values pending | Two stacks, same cost | Physical Powers combine capacity; repeated rounds require renewed choices; earlier retention memory does not exclude a copy; actual Ethereal grant and decline lifecycle |
| Ragnarok | Python five individually selected one-damage hits and imported target text; official v2.30 pp.14/24 grouped status rules; fresh printed values pending | Six hits, same three-Energy cost | 192 actual source paths compare every hit, target switches and deaths; shared snapshots, deferred Envenom, once-per-target Vulnerable, physical cleanup and Combat exchange; see selected hits |
| Carve Reality | Python legal optional target pairs and imported one-or-two-enemy text; official v2.30 pp.12/14/24 selection and grouped modifiers; fresh printed values pending | Four damage per selected enemy instead of three | 72 source scenarios cover every primary/other target pair, death, Block, independent Vulnerable, one Weak cleanup, deferred Envenom and full combat optional actions; see enemy choices |
| Choke | Python target Weak/Poison scaling and imported text; official v2.30 pp.14/24 hit rules; fresh printed values pending | Four base damage instead of three | 576 actual resource scenarios, eligible-token preservation, hit modifiers and payment; see resource-scaled cards |
| Reach Heaven | Python Miracle scaling and imported held-token text; official p.12 pay-before-resolve correction; fresh printed values pending | Two extra damage per remaining Miracle | 192 actual scenarios retain raw Python pre-payment snapshot damage beside equivalent explicit-Miracle-use results |
| Talk to the Hand | Python hit then repeated Miracle-count Block and imported text; official cap/sequencing applied; fresh printed values pending | Three base damage instead of two | 768 actual scenarios, post-payment tokens, separate Block facts, Dexterity, deferred Juggernaut and immediate victory |
| Dramatic Entrance | Recorded printed chosen-row correction, Python values and imported first-turn text; official row/Boss and round sequencing; fresh printed values pending | First-round bonus three instead of one | 288 row fixtures across rounds 1/2/4; full combat first-to-second-round behavior and physical Exhaust |
| Wreath of Flame | Python chosen-X gain/payment; imported lose-X text corrects actual-gain expiry at cap; official Strength cap/end-turn window; fresh printed check pending | Discards instead of Exhausting | 72 scenario groups enumerate all legal X payments; raw source expiry retained beside literal-X correction; see resource-scaled cards |
| Conjure Blade Power | Python starter-Strike tag bonus and imported scope; official v2.30 pp.14/24 hit modifiers; fresh printed values pending | Runtime stacked state | Shared actual-Power fixtures verify eligible hits, non-starter exclusion, Block/modifiers and absence of a Defend bonus |
| Conjure Blade card | Python chosen-X payment and X+1 stack grant; imported text; fresh printed check pending | X+2 grant | Every legal payment at zero through six Energy, independent physical Powers and additive Apotheosis interaction; see scoped bonuses |
| Apotheosis Power | Python tag-filtered stack effects and imported starter scope; official v2.30 pp.14/24 modifiers/cap; fresh printed values pending | Runtime stacked state | Starter upgrades across three non-Defect characters, non-starter exclusion, Dexterity, repeated hits and grants; see scoped bonuses |
| Apotheosis card | Python two-Energy cost, one-stack grant and persistent Power cleanup; imported text; fresh printed check pending | One Energy; same persistent grant | Python's redundant Exhaust flag does not override its Power cleanup; imported text has no Exhaust instruction; physical copies stack and remain in Powers |
| Escape Plan | Python actual draw-result continuation and imported Skill check; official v2.30 p.12 sequencing; fresh printed check pending | Unconditional Block before draw, matching Python/imported text | 480 shared-generator cases, all card kinds, draw prohibition, reshuffles, Dexterity/cap, mandatory callbacks and deferred abilities; see draw results |
| Judgment | Python seven-HP threshold/Ethereal and imported set-HP-to-zero text; official v2.30 pp.12/13 cleanup; fresh printed values pending | Eight-HP threshold, Retain replaces Ethereal | Actual card plays across thresholds and enemy Block; non-damage defeat, Poison release, hand lifecycle and immediate victory; see defeated tokens |
| The Bomb Powers (10/12) | Python non-Attack damage to ALL enemies; imported all-enemy text; official v2.30 p.12 end-turn timing; fresh printed values pending | Twelve damage instead of ten | Expiry-only callback, all rows and Boss, Block absorption, no Strength/Weak/Vulnerable hit modifiers |
| The Bomb card | Python two-Energy cost and three end-turn countdown; imported text; fresh printed check pending | Distinct twelve-damage Power; same duration | Independent physical countdowns, lethal expiry cleanup and immediate victory before Burn or other end-turn abilities; see timed Powers |
| Devotion Power | Python ordered Miracle/draw callback and imported text; official v2.30 p.12 post-draw timing; fresh printed check pending | Runtime independent durations | Miracle cap, hidden draw boundary and final callback before source Exhaust |
| Devotion card | Python one-Energy cost and three callbacks; imported expiry text; fresh printed check pending | Four callbacks instead of three | Shared timed-card fixtures, independent source copies and final Exhaust abilities; see timed Powers |
| Wraith Form Power | Python timed renewal callback; imported round protection; official v2.30 p.12 post-draw ability timing; fresh printed check pending | Runtime independent durations | Shared timed countdown renews one-HP budget except final tick; expiry Exhausts the physical source |
| Wraith Form card | Python cost/rounds and imported text; prior-loss cap correction carried from known gaps; fresh printed check pending | Three rounds instead of two | Immediate protection, independent physical copies, no budget refresh on reapplication; see timed Powers and HP-loss budgets |
| All-Out Attack | Python actual row/discard transitions and imported area icon; recorded printed row correction; official v2.30 pp.12/14 targeting and sequencing; fresh printed values pending | Three damage instead of two; same evidence limits | 144 shared-generator scenarios, both row choices and Boss, chosen discard, empty hand, deferred Reflex/After Image, physical cleanup order correction and immediate victory |
| Accuracy Power | Python token bonus parity; printed card pending | Stacks are runtime state | Scoped bonus, stacking and ordinary-Attack exclusion |
| Accuracy card | Python cost and stack grant; printed card pending | Cost zero; same evidence limits | Physical Power copies and later token damage |
| Blade Dance | Python two-token grant; printed card pending | Three tokens; same evidence limits | Named gains, overflow decisions and Accuracy interaction |
| Cloak and Dagger | Python values/order; official cap and overflow timing applied; printed card pending | Two tokens; same evidence limits | Shivs before Block and lethal overflow interruption |
| Storm of Steel | Python optional discard and count-based gain; printed card pending | Additional Shiv even for empty selection | Subset discards, overflow and deferred abilities |
| Infinite Blades Power | Python stack-scaled token callback; official ordinary turn timing; printed card pending | Stacks are runtime state | Post-draw gain, persistence and overflow before new actions |
| Infinite Blades card | Python cost and one-stack application; printed card pending | Two-stack application; same evidence limits | Future-turn activation and combined physical Powers |
| Slice | Python held-token conditional hit; printed card pending | Two base damage; same evidence limits | Live Shiv condition without token spending |
| Deflect | Python held-token condition and separate grants; official cap applied; printed card pending | Two base Block; same evidence limits | Separate Block facts and live token eligibility |
| Riddle with Holes | Python four-token Skill; printed card pending | Five tokens; same evidence limits | Larger token gains, overflow and Skill/Attack distinction |
| Unload | Python initial hit and separately targeted boosted tokens; printed card pending | Two extra token damage; same evidence limits | Captured count, targeting and parent completion |
| Dagger Spray | Recorded printed row correction/Python; fresh printed check pending | Three hits; same evidence limits | One chosen row, grouped modifiers and Boss waves |
| Deadly Poison | Python one-token application; official shared pool and tick; printed card pending | Zero Energy; same evidence limits | Shared-cap contention and later HP loss |
| Poisoned Stab | Python hit then Poison and Exhaust; terminal correction; printed card pending | Two Poison; same evidence limits | Ordered effects, Exhaust draws and lethal cleanup |
| Catalyst | Python doubling through resource addition; printed card pending | Tripling; same evidence limits | Live typed quantities and shared-cap multiplication |
| Bane | Python single hit with target-Poison bonus; printed card pending | Three base damage; same evidence limits | Target-specific conditional damage without token consumption |
| Noxious Fumes Power | Python chosen-enemy stack grant; official start-window ordering; printed card pending | Area Power remains separate | Captured gain and selectable target after draw/die |
| Noxious Fumes area Power | Recorded printed row correction; Python callback parity; fresh printed check pending | Distinct upgraded Power | Chosen row, shared Boss and scarce-token chance boundary |
| Noxious Fumes card | Python cost and distinct Power grant; fresh printed check pending | Same cost; switches enemy choice to row choice | Coexisting physical Powers and either turn-start ability order |
| Crippling Cloud | Recorded printed same-row correction; Python outcomes; fresh printed check pending | Two Poison instead of one | Poison then Weak, scarcity continuation and Exhaust |
| Bouncing Flask | Python sequential chosen targets; fresh printed check pending | Three placements instead of two | Repeated fresh choices, shared cap and deferred cleanup |
| Envenom Power | Python callback parity; fresh printed check pending | Stack-scaled Poison | Captured per-hit recipients and deferred liveness guards |
| Envenom card | Python cost and Power grant; fresh printed check pending | Cost two instead of three | Stacked physical copies, deferred hit reactions and Shiv persistence |
| Malaise | Python X quantities and Exhaust; fresh printed check pending | X+1 of both tokens | Weak then Poison, chosen payment, caps and zero-X cleanup |
| Skewer | Python repeat and zero-hit paths; fresh printed check pending | Two damage X times, replacing one damage X+1 times | Grouped X hits, modifier cleanup and no fake zero-hit reactions |
| Whirlwind | Recorded printed chosen-row correction; Python row and zero-X parity; fresh printed check pending | One extra wave | Captured X, row/Boss waves and zero-hit token cleanup |
| Leg Sweep | Python cost and ordered Block/Weak; fresh printed check pending | Four Block instead of three | Block-cap correction, event-time predicates and deferred cleanup |
| Distraction Power | Python callback parity; recorded printed token-addition interpretation; fresh printed check pending | Captured stacks scale Block; intentional correction to Python fixed-two callback | Enemy recipients, once-per-turn actual additions, two-application four-Block regression and captured-stack timing |
| Distraction card | Python cost and Power grant; printed card pending | Cost one instead of two | Physical persistence, deferred Block and next-turn reset |
| Heavy Blade | Printed rulebook p.7 inspected | Python verified; printed image pending | Behavior, tests and limits |
| Sentinel | Python any-player Block and caster-owned Exhaust Energy; imported text; fresh printed check pending | Three Block/three Energy | 20 actual solo play/Exhaust cases retained; native teammate Block and caster Energy checks, recipient-owned Juggernaut after cleanup, worker continuations; full multiplayer Combat remains outside existing support |
| Dark Embrace Power | Exhaust draw/exception confirmed by rulebook p.18; stacking/guard from references | Not a separate upgraded Power | Behavior and evidence limits |
| Feel No Pain Power | Python callback/localized text; printed check pending | Not a separate upgraded Power | Per-Exhaust Block, stack snapshots and cap correction |
| Metallicize Power | Python resource parity/localized text; printed check pending | Not a separate upgraded Power | End-turn ordering, protection and Block reset |
| Demon Form Power | Python resource parity; official timing correction; printed card pending | Not a separate upgraded Power | Post-draw Strength gain and cap |
| Demon Form card | Python costs/application; printed check pending | Same evidence limits | Next-turn activation and Strength-modified later hits |
| Metallicize card | Python costs/application; printed check pending | Same evidence limits | Persistent Power copies and repeated-turn protection |
| Feel No Pain card | Python costs/application; printed check pending | Same evidence limits | Physical copies, stacked ability and Fiend Fire interaction |
| Dark Embrace card | Python cost/application parity; printed check pending | Python cost parity; printed check pending | Card play and full Ethereal interaction |
| True Grit | Python reference parity; printed check pending | Python reference parity; printed check pending | Choices, interactions and solo limit |
| Survivor | Python values; printed check pending | Python values; printed check pending | Discard choices and cleanup-order correction |
| Reflex | Python reference parity; printed check pending | Python reference parity; printed check pending | Manual discard, reshuffles and Survivor interaction |
| Tactician | Python reference parity; printed check pending | Python reference parity; printed check pending | Self-Exhaust, Energy and chained draws |
| Bash | Python reference parity; printed check pending | Python reference parity; printed check pending | Hit/debuff order and status tokens |
| Twin Strike | Printed rulebook p.14 inspected and example tested | Python reference parity; printed check pending | Grouped hits and official example |
| Pommel Strike | Python reference parity; printed check pending | Python reference parity; printed check pending | Hit-then-draw order and terminal boundary |
| Shrug It Off | Python values; printed check pending | Python values; printed check pending | Block-before-draw and cap correction |
| Exhume | Costs/Exhaust from Python; exclusion from Python; printed check pending | Same evidence limits | Filtered recovery and source limitations |
| Headbutt | Python reference parity; printed check pending | Python reference parity; printed check pending | Discard-to-top choices and exact known draws |
| Warcry | Python values; printed check pending | Python values; printed check pending | Draw-then-topdeck and Dark Embrace timing correction |
| Finisher | Python reference parity; printed check pending | Python reference parity; printed check pending | Prior-Attack counts and zero-hit semantics |
| Sneaky Strike | Python reference parity; printed check pending | Python reference parity; printed check pending | Conditional refund and up-front affordability |
| Masterful Stab | Python fixed-cost reference; printed check pending | Same evidence limits | Combat HP history and conditional cost |
| Blood for Blood | Python reference parity; printed check pending | Python reference parity; printed check pending | Fixed discounts from shared HP history |
| Prepared | Python values; printed check pending | Python values; printed check pending | Draw-then-discard batches and cleanup correction |
| After Image Power | Python reference parity; printed check pending | Not a separate upgraded Power | One trigger per discard action and stack scaling |
| After Image card | Python reference parity; printed check pending | Python reference parity; printed check pending | Costs, physical copies and stacked Prepared interaction |
| Dagger Throw | Python values; printed check pending | Python values; printed check pending | Hit, draw and discard choices with Reflex/After Image |
| Acrobatics | Python values; printed check pending | Python values; printed check pending | Larger draws, reshuffles and observable choice boundaries |
| Calculated Gamble | Python body; printed check pending | Same evidence limits | Whole-hand replacement and explicit After Image discrepancy |
| Fiend Fire | Python values; official multi-hit rule applied; printed card pending | Same evidence limits | Snapshot-counted Exhaust and grouped hits |
| Burning Pact | Python reference parity; printed check pending | Python reference parity; printed check pending | Chosen Exhaust followed by printed draws and deferred abilities |
| Concentrate | Python reference parity; printed check pending | Python reference parity; printed check pending | Selected-count Energy, optional discards and explicit pile order |
| Body Slam | Python reference parity; printed check pending | Python reference parity; printed check pending | Live Block-to-damage composition and shared hit consequences |
| Offering | Python values; immediate-defeat correction; printed card pending | Same evidence limits | Ordered HP/Energy/draw, lethal boundary and shared history |
| Backflip | Python values; official Block cap applied; printed card pending | Same evidence limits | Block before draw, large hands and chance boundaries |
| Dash | Python values; immediate-victory correction; printed card pending | Same evidence limits | Hit before Block and multi-enemy terminal boundaries |
| Expertise | Python body; printed check pending | Same evidence limits | Shared hand-size deficits and partial known draws |
| Seeing Red | Python reference parity; printed check pending | Python reference parity; printed check pending | Up-front payment, capped Energy reward and Exhaust |
| Second Wind | Python body; printed check pending | Same evidence limits | Filtered Exhaust, derived counts and deferred draws |
| Purity | Python choices; printed check pending | Same evidence limits | Optional Exhaust bounds and distinct physical-copy abilities |
| Sever Soul | Python values and choice bounds; printed check pending | Same evidence limits | Hit before bounded Exhaust and terminal correction |
| Clash | Python legality and values; printed check pending | Same evidence limits | Shared all-Attacks hand requirement and public movement |
| Signature Move | Python legality and values; printed check pending | Same evidence limits | Inverse hand requirement and interaction with Clash |
| Master of Strategy | Python reference parity; printed check pending | Same evidence limits | Printed draw counts followed by Exhaust-triggered draw |
| Scrawl | Python reference parity; printed check pending | Same evidence limits | Fixed five-card draw, cost upgrade and large hands |
| Finesse | Python reference parity; printed check pending | Same evidence limits | Block/draw order and upgrade-only Exhaust removal |
| Flash of Steel | Python values; immediate-victory correction; printed card pending | Same evidence limits | Hit/draw order and upgrade-dependent Exhaust behavior |
| Flex | Python expiration parity; printed check pending | Same evidence limits | Captured actual Strength gain and one-shot expiration |
| Outmaneuver | Python direct-play parity; printed check pending | Same evidence limits | Retain-dependent Energy and physical-copy memory |
| Blur | Python values and condition; printed check pending | Same evidence limits | Separate Block grants from current-turn discard history |
| Battle Trance | Python lifecycle; printed check pending | Same evidence limits | Draw restriction, deferred abilities and opening-draw reset |
| Impervious | Python values; official Block cap applied; printed card pending | Same evidence limits | Capped Block, Exhaust and Body Slam consequences |
| Clothesline | Python values/order; defeated-token correction; printed card pending | Same evidence limits | Hit before Weak and the next enemy multi-hit |
| Uppercut | Python values; printed check pending | Weak argument ambiguity remains | Ordered debuffs, later Attack and source limitations |
| Rampage | Python live-count values/order; printed check pending | Same evidence limits | Exhaust-pile damage after chosen movement |
| Bludgeon | Python reference parity; printed check pending | Same evidence limits | Large numeric hits, affordability, absorption and overkill |
| Carnage | Python values/Ethereal; printed card pending | Same evidence limits | Played cleanup and Dark Embrace end-turn protection |
| Inflame | Python grant/costs; printed card pending | Same evidence limits | Permanent capped Strength, Power placement and Flex expiration |
| Impatience | Python condition; printed card pending | Same evidence limits | Conditional draw from a filtered public-hand count |
| Flechettes | Python hit counts; printed card pending | Same evidence limits | Filtered Skill counts and one grouped multi-hit Attack |
| Mind Blast | Python direct-play values; printed card pending | Same evidence limits | Live hand-size damage and physical-copy exclusion |
| Adrenaline | Python values/order; printed check pending | Same evidence limits | Energy before draw and cleanup-triggered abilities |
| Rupture | Repository-recorded printed order; Python/imported text agree | Same evidence limits | Strength before direct HP loss and shared cost history |
| Entrench | Python arithmetic; official cap correction; printed card pending | Same evidence limits | Live Block doubling, Exhaust removal and later Body Slam |
| Rage | Python per-Attack grants; official cap correction; printed card pending | Same evidence limits | Filtered Attack counts and separate Block gains |
| Disarm | Python Weak values; printed check pending | Same evidence limits | Capped Weak, Exhaust and later multi-hit protection |
| Terror | Python Vulnerable/cleanup; printed check pending | Same evidence limits | Vulnerable cancellation and upgrade-dependent Exhaust |
| Spot Weakness | Python solo parity; printed check pending | Same evidence limits | Shared die guard, numeric thresholds and later hit bonuses |
| Spirit Shield | Python separate grants; official cap correction; printed card pending | Same evidence limits | Hand-count repetition and cleanup-triggered reactions |
| Windmill Strike | Python ordinary-play Retain bonus; printed check pending | Same evidence limits | Per-copy Retain damage, physical movement and memory |
| Sands of Time | Python Retain-trait counts; printed check pending | Same evidence limits | Trait counts distinct from prior-turn retention memory |
| Perseverance | Python separate Retain grants; printed check pending | Same evidence limits | Per-copy conditional Block and independent gain events |
| Flying Sleeves | Python multi-hit/Retain values; printed check pending | Same evidence limits | Retain without a damage bonus and upgraded hit count |
| Tranquility | Python Calm/Retain/Exhaust; printed check pending | Same evidence limits | Ignored Calm re-entry and delayed Exhaust abilities |
| Eruption | Python hit-before-Wrath; immediate-victory correction; printed check pending | Same evidence limits | Up-front payment, old-stance hit and later Calm refund |
| Sash Whip | Python Calm-conditioned Weak; defeated-target correction; printed check pending | Same evidence limits | Printed stance conditions before queued reactions |
| Crush Joints | Python Wrath-conditioned Vulnerable; defeated-target correction; printed check pending | Same evidence limits | Hit consumption before conditional Vulnerable application |
| Vigilance | Python/imported any-player Block followed by caster-only Calm; fresh printed check pending | Three Block, same cost/Calm | 144 actual solo cases retained; native teammate recipient choice precedes only caster stance change; solo sole-recipient resolution, worker exchange and existing later Wrath/enemy absorption checks |
| Empty Fist | Python hit-before-Neutral; immediate-victory correction; printed check pending | Same evidence limits | Old-stance hit, later bonus removal and Calm exit |
| Crescendo | Python Wrath before upgraded draw, Retain/Exhaust; printed check pending | Same evidence limits | Public stance before hidden draw and delayed Exhaust abilities |
| Empty Body | Python Block before Neutral; capped Block correction; printed check pending | Same evidence limits | Calm refund, delayed re-entry and later Wrath removal |
| Empty Mind | Python draw before Neutral; printed check pending | Same evidence limits | Hidden draw boundary, blocked draws and delayed stance abilities |
| Inner Peace | Python Calm draw versus entry branch; printed check pending | Same evidence limits | Branch visibility and delayed draw-triggered stance changes |
| Fear No Evil | Python hit then Wrath-only Calm; immediate-victory correction; printed check pending | Same evidence limits | Old-stance hit, delayed abilities and final-enemy termination |
| Indignation | Python and recorded printed-row correction; fresh physical check pending | Same evidence limits | Conditional enemy/row decisions and later multi-hit Vulnerable |
| Rushdown Power | Python Power callbacks; official delayed-draw FAQ; printed card check pending | Stacks are runtime state | Once-per-turn Wrath entry, stack snapshots and owner scope |
| Rushdown card | Python cost and two-stack application; printed check pending | Three-stack application; same evidence limits | Combined physical Powers and next-turn draw reactivation |
| Tantrum | Python hits and placement; official Rushdown FAQ verified; printed values pending | Two-hit upgrade; same evidence limits | Printed placement before triggered redraw and victory correction |
| Mental Fortress Power | Python inline Power/localized text; printed check pending | Stacks are runtime state | Per-change Block, cap correction and simultaneous Rushdown window |
| Mental Fortress card | Python cost and one-stack application; printed check pending | Two-stack application; same evidence limits | Block-derived Body Slam damage and Wrath/enemy absorption |
| Like Water Power | Python conditional end-turn Block; imported card text lists no stack bound; printed check pending | Stacks are runtime state | Calm eligibility, Block cap and selectable end-turn order; Python 999 sentinel intentionally removed |
| Like Water card | Python cost and one-stack application; printed check pending | Two-stack application; same evidence limits | Calm-only protection over full turns and stacked physical copies |
| Simmering Fury Power | Python Wrath modifier and localization; printed check pending | Stacks are runtime state | Passive per-stack damage, live removal and unchanged Strength |
| Conclusion Power | Python one-stack play denial; pinned nonpositive denial and later removal; printed check pending | No upgrade | Capped applications, owner-scoped blocking and end-turn release |
| Meditate | Python/imported text cost, recover one with Retain, Calm and play denial; printed check pending | Recover two; same evidence limits | Every discard selection, temporary retention and next-turn release |
| Conclude | Repository-recorded printed row correction; fresh physical check pending | Three hits instead of two; same evidence limits | One row/Boss hit group followed by play denial |
| Third Eye | Python/imported text Block 2 then Scry 3; printed check pending | Block 3 then Scry 5; same evidence limits | Every inspection subset, Block cap and actual-gain interaction |
| Cut Through Fate | Python/imported text hit 1, Scry 2, draw 1; printed check pending | Hit 2, Scry 3, draw 1; same evidence limits | Inspection-driven draws, reshuffle placement and immediate-victory correction |
| Just Lucky | Python/imported text hit 1, die 1–3 Scry 1 / 4–6 Block 1; printed check pending | Hit 2, Scry 2; same evidence limits | Every face, modified face, guarded no-roll state and lethal correction |
| Foresight Power | Python/imported text before-draw Scry; fresh printed check pending | Stacks are runtime state | Stack-scaled inspection before normal draw and die |
| Foresight card | Python/imported text cost 1 and three-stack grant; fresh printed check pending | Four-stack grant; same evidence limits | Persistent physical copies and seven-stack inspections across turns |
| Weave | Python/imported text hit 1 and Scry replacement with +5; fresh printed check pending | Hit 2 with +6; same evidence limits | Distinct physical copies, fresh targets, free play and one-play bonus |
| Time Warp Power | Python replacement play allowance; independent printed check pending | Allowance is runtime count | Countdown, persistent zero gate, Weave and explicit enemy refresh |
| Simmering Fury card | Python cost and one-stack application; printed check pending | Two-stack application; same evidence limits | Wrath multi-hits, stance exit and stacked bonuses beyond Strength |
| Halt | Python ordered Block and Wrath condition; printed check pending | Larger conditional grant; same evidence limits | Separate grants, caps, delayed stance changes and Body Slam |
| Wallop | Python HP-loss-derived Block; printed/overkill checks pending | Larger hit; same evidence limits | Shared HP difference, shields, caps, healing and victory correction; Footwork icon bonus intentionally corrects Python (notes) |
| Flurry of Blows | Python stance-history hit count; printed check pending | Three-hit conditional group; same evidence limits | Captured count, deferred stance changes and full-turn reset |
| Ironclad Strike (`BGStrike_R`) | Python `strike_red` and imported Hit text; fresh printed check pending | Two damage; same evidence limits | Cost one, starter/Strike metadata, shared hit modifiers and 96 replay cases |
| Ironclad Defend (`BGDefend_R`) | Python `defend_red` and imported Block text; fresh printed check pending | Two Block to any player per imported text; solo recipient only | Cost one, starter metadata, Block cap and 16 replay cases; multiplayer recipient remains unsupported |
| Silent Strike (`BGStrike_G`) | Python `strike_green` and imported Hit text; fresh printed check pending | Two damage; same evidence limits | Cost one, starter/Strike metadata, shared hit modifiers and 96 replay cases |
| Silent Defend (`BGDefend_G`) | Python `defend_green` and imported Block text; fresh printed check pending | Two Block to any player per imported text; solo recipient only | Cost one, starter metadata, Block cap and 16 replay cases; multiplayer recipient remains unsupported |
| Watcher Strike (`BGStrike_W`) | Python `strike_watcher` and imported Hit text; fresh printed check pending | Two damage; same evidence limits | Cost one, starter/Strike metadata, shared hit modifiers and 96 replay cases |
| Watcher Defend (`BGDefend_W`) | Python `defend_watcher` and imported Block text; fresh printed check pending | Two Block to any player per imported text; solo recipient only | Cost one, starter metadata, Block cap and 16 replay cases; multiplayer recipient remains unsupported |
| Neutralize | Python `neutralize` and imported Hit/Weak text; fresh printed check pending | Two damage then one Weak; same evidence limits | Zero-cost ordered hit/Weak, caps, 288 replay cases and immediate-victory correction |
| Ghostly Armor | Python `ghostly_armor` and imported text; fresh printed check pending; rarity corrected to uncommon from Python rarity catalog (printed rarity pending) | Same evidence limits | 16 actual solo source cases plus both-variant native self/other recipient checks; caster Block modifiers, immutable paid-card continuation and independent Burst targets; sole-player choice resolves directly; full multiplayer Combat remains unsupported (recipient rules) |
| Protect | Python `protect` and imported text; fresh printed check pending | Same evidence limits | 16 actual solo source cases plus both-variant native self/other recipient checks; caster Block modifiers, immutable paid-card continuation and independent Burst targets; sole-player choice resolves directly; full multiplayer Combat remains unsupported (recipient rules) |
| Good Instincts | Python `good_instincts` and imported text; fresh printed check pending | Same evidence limits | 16 actual solo source cases plus both-variant native self/other recipient checks; caster Block modifiers, immutable paid-card continuation and independent Burst targets; sole-player choice resolves directly; full multiplayer Combat remains unsupported (recipient rules) |
| Swift Strike | Python `swift_strike` and imported text; fresh printed check pending | Same evidence limits | Ordinary modifiers, Strike-name metadata and physical cleanup; optional multiplayer row swap remains unsupported |
| Blind | Python `blind` and imported text; fresh printed check pending | Same evidence limits | Weak cap and Exhaust cleanup |
| Trip | Python `trip` and imported text; fresh printed check pending | Same evidence limits | Vulnerable cap, up-front cost and Exhaust cleanup |
| Limit Break | Python `limit_break` and imported text; fresh printed check pending | Same evidence limits | Live Strength doubling, cap eight and upgrade-only Exhaust removal |
| Cleave | Python `cleave` and imported text; fresh printed check pending | Hit 3; same evidence limits | Cost 1, chosen-row/Boss hit 2; row choices, modifiers, previews and worker exchange |
| Consecrate | Python `consecrate` and imported text; fresh printed check pending | Hit 2; same evidence limits | Cost 0, chosen-row/Boss hit 1; row choices, modifiers, previews and worker exchange |
| Die Die Die | Python `die_die_die` and imported text; fresh printed check pending | Hit 4; same evidence limits | Cost 1, chosen-row/Boss hit 3; Exhaust; row choices, modifiers, previews and worker exchange |
| Grand Finale | Python `grand_finale` and imported text; fresh printed check pending | Hit 12; same evidence limits | Cost 0, chosen-row/Boss hit 10; empty draw-pile legality; row choices, modifiers, previews and worker exchange |
| Shockwave | Python `shockwave` and imported text; fresh printed check pending | Weak two, same row; same evidence limits | Cost two, chosen-row Vulnerable one then Weak one; Exhaust; row choices, modifiers, previews and worker exchange |
| Injury | Python only; imported localization absent; printed check pending | No upgrade | Unplayable, ordinary discard; shared held-card cleanup fixtures |
| Writhe | Python `writhe` and imported text; fresh printed check pending | No upgrade | One Energy, playable empty body and Exhaust; shared held-card cleanup fixtures |
| Clumsy | Python only; imported localization absent; printed check pending | No upgrade | Unplayable, end-turn Ethereal Exhaust; shared held-card cleanup fixtures; nested Feel No Pain/Decay ordering unresolved (notes) |
| Regret | Python `regret` and imported text; fresh printed check pending | No upgrade | Unplayable, mandatory per-copy Retain; shared held-card cleanup fixtures |
| Decay | Python `decay` and imported text; fresh printed check pending | No upgrade | End-turn one damage, Block absorption without hit modifiers; shared held-card cleanup fixtures; nested Exhaust ability ordering unresolved (notes) |
| Doubt | Python `doubt` and imported text; fresh printed check pending | No upgrade | End-turn one Weak, token cap three; shared held-card cleanup fixtures |
| Shame | Python `shame` and imported text; fresh printed check pending | No upgrade | End-turn loss of one Block, bounded at zero; shared held-card cleanup fixtures |
| Pain | Python `pain` and imported text; fresh printed check pending | No upgrade | End-turn one direct HP loss only with two or fewer held cards; shared held-card cleanup fixtures |
| Backstab | Python `backstab` and imported text; fresh printed check pending | Same evidence limits | Live target-full-HP bonus before ordinary hit modifiers; Exhaust |
| Perfected Strike | Python `perfected_strike` and imported text; fresh printed check pending; rarity corrected to uncommon from Python rarity catalog (printed rarity pending) | Same evidence limits | Filtered Strike hand count excludes playing physical copy; live per-Strike scaling |
| Foreign Influence | Python `foreign_influence` and imported text; fresh printed check pending | Same evidence limits | Solo damage branch only; printed other-player Attack-copy option remains unsupported per known gaps |
| Predator | Python `predator` and imported text; fresh printed check pending | Same evidence limits | Hit then draw two immediately; final-enemy victory interrupts draw; imported any-player draw recipient remains solo-only |
| Dodge And Roll | Python `dodge_and_roll` and imported text; fresh printed check pending | Same evidence limits | Two/three separate capped Block grants; any-player recipients remain solo-only |
| Prostrate | Python `prostrate` and imported text; fresh printed check pending; rarity corrected to uncommon from Python rarity catalog (printed rarity pending) | Same evidence limits | Block one/two before one token; separate capped resources; Miracle capacity |
| Pray | Python `pray` and imported text; fresh printed check pending | Same evidence limits | Token gain then two draws and no-draw lock; deferred Exhaust draws respect lock; Miracle capacity |
| Collect | Python `collect` and imported text; fresh printed check pending | Same evidence limits | Two/three tokens; cost one and Exhaust; Miracle capacity |
| Deus Ex Machina | Python `deus_ex_machina` and imported text; fresh printed check pending | Same evidence limits | Two/three tokens; cost zero and Exhaust; Miracle capacity |
| Worship | Python `worship` and imported text; fresh printed check pending | Same evidence limits | Chosen X payment then X+1 tokens; upgrade adds Retain; Exhaust; Miracle capacity |
| Brilliance | Python `brilliance` and imported text; fresh printed check pending | Same evidence limits | Two/three damage per post-payment stored token; grouped zero-hit cleanup and modifiers; Miracle capacity |
| Study Power | Python `powers.study` and imported Calm/draw text; fresh printed check pending | Captured stacks determine draws; intentional correction to Python fixed-two behavior | Owner-scoped post-draw start window; Calm checked at trigger time; draw prevention and hidden preview boundary |
| Study card | Python `cards.study` cost two and two-stack grant; imported text; printed check pending | Cost one; same evidence limits | Persistent physical copies combine stacks and draw four from two Studies; full-turn normal draw then Study |
| Berserk Power | Repository-recorded printed row correction; Python callback/imported text; fresh printed check pending | Stacks scale damage per Exhaust | Fresh chosen row including Boss, ordinary damage independent of hit modifiers, captured stacks and deferred resolution |
| Berserk card | Python cost one and one-stack grant; printed check pending; rarity corrected to rare from Python rarity catalog (printed rarity pending) | Two-stack grant; same evidence limits | Persistent physical Powers; Fiend Fire finishes before per-copy Exhaust reactions |
| A Thousand Cuts Power | Repository-recorded printed row correction; Python callback/imported text; fresh printed check pending | Runtime stacks scale ordinary damage | One fresh row/Boss choice per reshuffle, deferred until printed draw finishes; hit modifiers do not apply |
| A Thousand Cuts card | Python cost two and five-stack grant; printed check pending | Seven-stack grant; same evidence limits | Stacked physical copies, draw/reshuffle trigger and Battle Trance draw lock before reaction |
| Juggernaut Power | Python callback/imported text; official Block cap and actual-gain correction (notes); fresh printed check pending | Runtime stacks scale damage | One fresh enemy choice per positive gain event, including gains reaching 20; zero actual gains do not trigger |
| Juggernaut card | Python cost two/one-stack grant; printed check pending | Two-stack grant; same evidence limits | Physical copies, separate Dodge and Roll grants, captured trigger amounts and modifier-independent damage |
| Sadistic Nature Power | Python `powers.sadistic` callbacks/imported text; fresh printed check pending | Runtime stacks scale damage per token | Actual new-token count and captured recipient; capped attempts/player debuffs excluded; Python groups one application event into one scaled damage effect (independent printed grouping check pending) |
| Sadistic Nature card | Python cost one/one-stack grant; printed check pending; rarity corrected to uncommon from Python rarity catalog (printed rarity pending) | Two-stack grant; same evidence limits | Combined physical Powers, Shockwave row recipients, shared Poison scarcity and deferred liveness |
| Madness / Free Card Power | Python `powers.free_card`, imported Madness card and Power text; fresh printed check pending | One-use capped state; no upgraded Power | Any typed card cost waived, including explicit X=0; consume at start and expire after end-turn abilities; overlapping/autoplay convention remains qualified (notes) |
| Madness card | Python cost zero/one-use grant, imported card text; fresh printed check pending | Adds Retain; same evidence limits | Exhaust, zero Energy Attack/Skill/Power/X plays and unspent next-turn expiry |
| Swivel / Free Attack Power | Python `powers.free_attack`, imported Swivel card and Power text; fresh printed check pending | One-use capped state; no upgraded Power | Only Attack costs waived, explicit X=0, zero-cost use consumes it, end-turn expiry; overlapping/autoplay convention qualified (notes) |
| Swivel card | Python cost two/self Block two then caster-owned free Attack; imported text; fresh printed check pending | Block three to any player | 16 actual solo cases retained; native base remains self-only, upgrade selects teammate Block before granting free Attack only to caster; worker continuation, intervening Skill and Madness overlap checks |
| Corruption Power | Python `powers.corruption`; imported card/Power localization absent; printed check pending | One-stack persistent state | Filtered Skill cost waiver and captured Exhaust cleanup, including autoplay and suspended choices (notes) |
| Corruption card | Python `cards.corruption` cost three and one-stack grant; localization absent; printed check pending | Cost two; same evidence limits | Physical Power persistence, True Grit with Dark Embrace/Feel No Pain, retained Skills across turns and X=0 |
| Bullet Time | Python `cards.bullet_time` and known returned-copy gameplay gap; imported localization absent; printed check pending | Cost two instead of three; same evidence limits | Draw lock before current-hand free grants; later draws/recovery excluded; retained grants expire at turn end; leaving-and-returning copies lose the grant by Python convention, official interpretation unresolved (notes) |
| Thinking Ahead | Python values and imported draw-then-topdeck text; corrects pre-draw hand guard (notes); fresh printed check pending; rarity corrected to uncommon from Python rarity catalog (printed rarity pending) | Draw three instead of two; same evidence limits | Every post-draw choice, initially empty hands, draw locks, Exhaust and deferred Dark Embrace draws |
| Iron Wave Spear option | Python hit two/Block one and imported hit/Block text; fresh printed check pending; rarity metadata common from Python catalog, not a claim of a physical reward category | No upgrade | Unplayable Status definition used as a printed branch; hit modifiers apply without a separate option card play |
| Iron Wave Shield option | Python hit one/Block two and imported hit/Block text; fresh printed check pending; rarity metadata common from Python catalog, not a claim of a physical reward category | No upgrade | Unplayable Status definition used as a printed branch; final-enemy hit stops later Block |
| Iron Wave | Python cost one, hit one/Block one; imported text; printed check pending | Ordered Spear/Shield alternatives; same evidence limits | Original enemy target preserved, one Attack play, parent Weak/Vulnerable lifetime correction, deferred cleanup and immediate-victory correction (timing) |
| Become Almighty option | Python one Strength and imported icon count; fresh printed check pending | Two Strength; same evidence limits | Unplayable Status alternative; selected Wish branch gains capped Strength without a second play |
| Live Forever option | Python ten Block and imported Block placeholder; fresh printed check pending | Fifteen Block; same evidence limits | Unplayable Status alternative; official cap correction and actual Block-gain reactions |
| Fame and Fortune option | Python four Miracles and imported icon count; fresh printed check pending | Five Miracles; same evidence limits | Unplayable Status alternative; Miracle gains stop at five (notes) |
| Wish | Python cost three/options and imported choose-one text; fresh printed check pending | Selects all upgraded alternatives; same evidence limits | One parent Skill and Exhaust; original payment before choice, selected resource before deferred abilities (timing) |
| Anger | Python hit one/cost zero and imported topdeck text; fresh printed check pending | Hit two; same evidence limits | Shared hit modifiers then parent topdeck cleanup, exact known redraw and final-enemy boundary |
| Setup | Python Energy one and imported any-player text; fresh printed check pending | Energy two; same evidence limits | Cost zero, Energy cap six and Exhaust; teammate recipient remains unsupported |
| Panacea | Python and imported clear-Weak/Vulnerable text; fresh printed check pending | Any player becomes all players; solo only | Cost zero, Retain, Exhaust and ordered live token removal; multiplayer recipients remain unsupported |
| Piercing Wail | Python Block one then row Weak one and imported text; fresh printed check pending | Block three; same evidence limits | Block cap before choice, one row/Boss and Exhaust, deferred resource reactions |
| Vault | Python and imported non-Retain discard/draw five/gain three Energy; fresh printed check pending | Cost two instead of three; same evidence limits | Filtered simultaneous manual discard, no hand limit, shuffle parity, draw lock and deferred discard abilities; Energy-sorted discard order needs Goal 2 resolution for top-discard effects (audit) |
| Dexterity Power | Python persistent stack tracking and imported Footwork per-icon bonus; fresh printed check pending | Stacks are runtime state | Shared typed card Block quantities, uncapped stacks (correcting Python sentinel 999), removal and owner scope; Wallop correction (notes) |
| Footwork | Python cost two/one persistent Dexterity and imported per-icon text; fresh printed check pending | Adds Retain; same cost and grant | Physical Power copies stack, persist across turns, modify later Attacks/Skills and respect Block cap (notes) |
| Burn | Python unplayable end-turn one damage and imported text; fresh printed check pending; rarity metadata common from Python catalog, not a claim of a physical reward category | No upgraded definition in frozen inventory | Block absorption, fixed non-hit damage, lethal cleanup boundary and Exhaust-to-supply (rules) |
| Dazed | Python/imported unplayable Ethereal; official p.24 supply destination and p.18 failed-play treatment; rarity metadata common from Python catalog, not a claim of a physical reward category | No upgrade | Ethereal or Havoc Exhaust returns the card to supply and can trigger Feel No Pain. Failed Mayhem and Distilled Chaos attempts discard Daze. The printed p.18 Exhaust example uses Slimed; see autoplay |
| Slimed (`BGSlimed`) | Python legacy/manual-only Status, cost one and Exhaust; no separate matching imported key found; rarity metadata common from Python catalog, not a claim of a physical reward category | No upgrade | Return to supply; distinct from mandatory-payment Void/Slimed reference variant; fresh printed variant mapping unresolved |
| Void/Slimed (`BGVoidCard`) | Python and imported immediate one-Energy payment/Exhaust on draw; fresh printed check pending; rarity metadata common from Python catalog, not a claim of a physical reward category | No upgrade | Mandatory callback before next draw; insufficient Energy leaves a playable cost-one Status; return to supply (timing) |
| Duality Block option | Python fixed two Block, explicitly excludes Dexterity; imported Yin text; printed check pending; rarity metadata special from Python catalog, not a claim of a physical reward category | No upgrade | Unplayable Status body only; Block cap and no card bonus; Relic lifecycle outside scope |
| Duality damage option | Python fixed two non-hit damage and chosen enemy; imported Yang text; printed check pending; rarity metadata special from Python catalog, not a claim of a physical reward category | No upgrade | Unplayable Status body only; Strength/Weak/Vulnerable independence and target choice; Relic lifecycle outside scope |
| Gremlin Horn draw option | Python draw one and imported Versatility text; printed check pending; rarity metadata special from Python catalog, not a claim of a physical reward category | No upgrade | Unplayable Status body only, exact known draw; Relic lifecycle outside scope |
| Gremlin Horn Energy option | Python gain one Energy and imported Throughput text; printed check pending; rarity metadata special from Python catalog, not a claim of a physical reward category | No upgrade | Unplayable Status body only, capped Energy; Relic lifecycle outside scope |
| Combust Power | Python active body and recorded printed chosen-row correction; imported once-per-turn text; fresh printed check pending | Runtime stacks scale fixed non-hit damage | Row/Boss targets, shared manual/fallback allowance and no HP loss; unused automatic fallback remains qualified (notes) |
| Combust card | Python cost one/one-stack grant and imported text; fresh printed check pending | Two-stack grant, same cost | Physical persistent copies, fresh-turn reset and reapplication without refreshing a spent use |
| Battle Hymn Power | Python active callback and imported once-per-turn/Wrath text; fresh printed check pending | Runtime stacks scale both base and Wrath bonus | Chosen-enemy non-hit damage, ordinary hit modifiers excluded; shared manual/fallback allowance (qualification) |
| Battle Hymn card | Python cost one/one-stack application and imported text; fresh printed check pending | Two stacks at the same cost | Combined physical Powers, live stance bonus and unchanged hit tokens |
| Barricade card | Python persistent flag/cost two and imported keep-leftover-Block text; fresh printed check pending | Cost one, same effect | Physical Power copies, capped live Block after damage, repeated turn resets and normal Energy reset (notes) |
| Barricade retention policy | Elixir structural representation of Python `player_barricade`, not an extra inventoried Python Power | Boolean semantics via maximum one stack | Shared Power reset policy; additional physical copies do not multiply Block or create gain events |
| Omega Power | Python callback, repository-recorded printed chosen-row correction and imported end-turn text; fresh printed check pending | Runtime stacks scale fixed non-hit damage | Chosen row/Boss, shields, unchanged hit tokens, repeated turns and immediate victory before discard |
| Omega card | Python cost three/five-stack application and imported text; fresh printed check pending | Six-stack application at the same cost | Persistent physical copies combine, no manual activation, fresh end-turn choices |
| Panache Power | Python conditional row callback and imported empty-hand text; official p.12/24 timing interpretation; fresh printed check pending | Runtime stacks scale fixed non-hit damage | Live hand condition at chosen ability resolution; intentional Python/Ethereal ordering correction (notes) |
| Panache card | Python zero cost/three-stack application and imported text; fresh printed check pending; rarity corrected to uncommon from Python rarity catalog (printed rarity pending) | Five-stack application | Combined physical Powers leave hand, making later end-turn conditions eligible; one fresh row/Boss choice per eligible turn |
| Nirvana Power | Python Scry callback and imported text; official Block cap and deferred card-ability timing; fresh printed check pending | Runtime stacks scale Block | Nonempty Scry only, every discard subset, draw-lock independence and no Dexterity on ability Block |
| Nirvana card | Python cost one/one-stack grant and imported text; fresh printed check pending | Two-stack grant at the same cost | Combined physical Powers; Third Eye finishes Scry and cleanup before stacked ability Block |
| Tools of the Trade Power | Python inline Power and repeated draw-one/discard-one transition; imported start-turn text; fresh printed check pending | Runtime stacks repeat separate pairs | Post-opening draw, Reflex/After Image before next pair, draw locks and reshuffles; stacked printed timing remains qualified (notes) |
| Tools of the Trade card | Python cost one/one-stack grant and imported text; fresh printed check pending | Cost zero, same grant | Physical Power copies combine; next-turn opening draw and sequential choices finish before Play resumes |
| Evolve Power | Python inline callback, recorded printed eligible-status correction and imported text; fresh printed check pending | Runtime stacks scale draws | Board-game-status tag only; excludes Curses/untagged options, respects draw lock and reshuffles, deferred until printed draws finish (filter) |
| Evolve card | Python cost one/one-stack grant and imported text; fresh printed check pending | Cost zero, same grant | Combined physical copies, multiple eligible draws and parent Exhaust before additional draws |
| Fire Breathing Power | Python inline callback, recorded printed eligible-draw/row correction and imported text; fresh printed check pending | Runtime stacks scale fixed damage | Curses OR board-game-status tag, one row/Boss per event, excludes untagged options; printed draws finish before deferred targets; queued ability skips row choice when no enemies survive (notes) |
| Fire Breathing card | Python cost one/two-stack grant and imported text; fresh printed check pending | Three-stack grant, same cost | Combined physical copies, simultaneous Evolve abilities and multiple eligible draws; hit modifiers excluded |
| Deva Form Power | Python Miracle callback and imported start-turn icons; official post-draw/die start timing; fresh printed check pending | Runtime stacks scale token grant | Persistent capped Miracles with the turn-start timing corrected (notes) |
| Deva Form card | Python cost two/one-stack application and imported text; fresh printed check pending | Two stacks, same cost | Combined physical copies grant on later turns; repeated cap and ordinary Energy reset checked |
| Invincible player Power | Python `BGIntangible` cap/clear behavior and imported Apparition total-loss text; fresh printed check pending | Fixed one-stack policy | Shared HP budget, prior loss and reapplication; clear before next opening draw (notes) |
| Apparition | Python one-Energy cap grant, Ethereal and Exhaust; imported text; fresh printed check pending; rarity corrected to uncommon from Python rarity catalog (printed rarity pending) | Removes Ethereal, same effect/cost | Enemy multi-hit protection through the round, physical Exhaust, expiry and unplayed-card cleanup without granting protection |

## Open card rulings

| Issue | Current implementation or boundary | Needed resolution |
| --- | --- | --- |
| Exhausting virtual card copies | Python's transient copy disappears without ordinary Exhaust cleanup, so an Exhaust destination alone does not trigger Feel No Pain. Native copies retain that qualified convention. | Whether such a virtual Exhaust copy should produce an Exhaust event. |
| Competing double/triple multipliers | One grant applies to an original; others wait. The native selector retains Python's larger-multiplier-first convention. | Which grant takes priority when the written one-multiplier rule permits more than one candidate. |
| Corpse Explosion attached to a Boss | Its single physical attachment is implemented. Marked-Boss damage currently uses Python's nominal stored row; ordinary marked enemies and a neighboring Boss are tested separately. | Whether the marked Boss's death affects all rows or one selected row. |
| Copied Shiv damage modifiers | Real Shiv uses enter nonphysical history. The recorded base damage provisionally includes the original token-specific Accuracy/per-use bonus, matching Python; copies use the copying player's live ordinary modifiers. | Whether to retain that boosted base or start from one damage and apply copying-player token modifiers. |
| Copied Shiv card identity | The original token remains a non-card Attack. Python's copied surrogate follows the transient card-copy lifecycle and increments card counters; native copying retains that qualified convention. | Whether the copied token should remain a non-card Attack for card-play facts/counters. |

## Defect and Orbs

This batch targets the base-game rules in v2.30 for the existing solo Combat
interface. The published game supports 1–4 players. Fresh printed card values
remain pending except where specific printed evidence is cited.

| Entity | Base evidence | Upgrade evidence | Detail |
| --- | --- | --- | --- |
| StrikeBlue | Python catalog and imported card text | Python upgrade values and imported changes where specified | Starter Strike trait and cost-only upgrade. |
| DefendBlue | Python catalog and imported card text | Python upgrade values and imported changes where specified | Upgrade selects a Block recipient. |
| Leap | Python catalog and imported card text | Python upgrade values and imported changes where specified | Optional row-switch text has no effect in solo combat. The Python and Elixir Combat interfaces do not implement a multiplayer row switch. |
| Skim | Python catalog and imported card text | Python upgrade values and imported changes where specified | Shared draw and reshuffle rules. |
| BeamCell | Python catalog and imported card text | Python upgrade values and imported changes where specified | Base debuff checks the shared die. Upgrade always applies it after the hit. |
| GoForTheEyes | Python catalog and imported card text | Python upgrade values and imported changes where specified | Base debuff checks the shared die. Upgrade always applies it after the hit. |
| Melter | Python catalog and imported card text | Python upgrade values and imported changes where specified | Clears the target’s Block before the hit. |
| SweepingBeam | Python catalog and imported card text | Python upgrade values and imported changes where specified | One chosen row and any Boss, followed by a draw. |
| Sunder | Python catalog and imported card text | Python upgrade values and imported changes where specified | The hit itself must defeat its target to gain Energy. |
| DoubleEnergy | Python catalog and imported card text | Python upgrade values and imported changes where specified | Doubles Energy after payment, subject to the normal cap. |
| Zap | Python catalog and imported card text | Python upgrade values and imported changes where specified | One Channel with a cost-only upgrade. |
| Darkness | Python catalog and imported card text | Python upgrade values and imported changes where specified | One Channel with a cost-only upgrade. |
| BallLightning | Python catalog and imported card text | Python upgrade values and imported changes where specified | Hit before Channel. Full slots use the shared Orb choice. |
| ColdSnap | Python catalog and imported card text | Python upgrade values and imported changes where specified | Hit before Channel. Full slots use the shared Orb choice. |
| Coolheaded | Python catalog and imported card text | Python upgrade values and imported changes where specified | Upgraded draw follows the completed Channel. |
| Glacier | Python catalog and imported card text | Python upgrade values and imported changes where specified | Upgrade chooses a Block recipient before Channel. |
| DoomAndGloom | Python catalog and imported card text | Python upgrade values and imported changes where specified | Hits one chosen row and any Boss before Channel. |
| Rainbow | Python catalog and imported card text | Python upgrade values and imported changes where specified | Three ordered Channels. Upgrade removes Exhaust. |
| Tempest | Python catalog and imported card text | Python upgrade values and imported changes where specified | Channels one at a time using the paid X, with one more Channel on upgrade. |
| ReinforcedBody | Python catalog and imported card text | Python upgrade values and imported changes where specified | The upgrade has two distinct Block icons and allows X = 0. |
| Barrage | Python catalog and imported card text | Python upgrade values and imported changes where specified | A shared hit group uses the total Orb count once. |
| Blizzard | Python catalog and imported card text | Python upgrade values and imported changes where specified | Frost count gives distinct hits against one chosen row and any Boss. Zero-hit token handling follows the existing hit group. |
| ThunderStrike | Python catalog and imported card text | Python upgrade values and imported changes where specified | Lightning count gives distinct hits against one chosen row and any Boss. Zero-hit token handling follows the existing hit group. |
| ChargeBattery | Python catalog and imported card text | Python upgrade values and imported changes where specified | Checks for at least three filled slots after gaining Block. |
| CompileDriver | Python catalog and imported card text | Python upgrade values and imported changes where specified | Draws after the hit for distinct types in the current Orb pool. |
| Stack | Python catalog and imported card text | Python upgrade values and imported changes where specified | Any player receives Orb-scaled Block, with one card Block modifier applied. |
| Streamline | Python catalog and imported card text | Python upgrade values and imported changes where specified | Current physical Powers in play reduce cost to a minimum of zero. Rulebook v2.30 p.18 confirms discard-pile Streamline uses the same current cost. |
| MeteorStrike | Python catalog and imported card text | Python upgrade values and imported changes where specified | Current physical Powers in play reduce cost to a minimum of zero. Rulebook v2.30 p.18 confirms discard-pile Streamline uses the same current cost. |
| ForceField | Python catalog and imported card text | Python upgrade values and imported changes where specified | Current physical Powers in play reduce cost to a minimum of zero. Rulebook v2.30 p.18 confirms discard-pile Streamline uses the same current cost. |
| Dualcast | Python catalog and imported card text | Python upgrade values and imported changes where specified | Rulebook v2.30 p.16 confirms one selected Orb resolves twice with independent targets. |
| MultiCast | Python catalog and imported card text | Python upgrade values and imported changes where specified | One selected Orb Evokes X or X+1 times. |
| Chaos | Python catalog and imported card text | Python upgrade values and imported changes where specified | Channels one Orb according to the locked shared die brackets. |
| Reprogram | Python catalog and imported card text | Python upgrade values and imported changes where specified | Gains Strength before removing all Orbs. Removal leaves slots available. |
| Hyperbeam | Python catalog and imported card text | Python upgrade values and imported changes where specified | Hit one chosen row plus any Boss before removing all Orbs without Evoking. |
| Capacitor | Python catalog and imported card text | Python upgrade values and imported changes where specified | Adds slots without affecting held Orbs. Base values also shown on the publisher component photo. |
| FTL | Python catalog and imported card text | Python upgrade values and imported changes where specified | Checks completed plays before rewarding the first card of the turn. |
| Hologram | Python catalog and imported card text | Python upgrade values and imported changes where specified | Retrieves one discard after gaining Block. Upgrade removes Exhaust. |
| Seek | Python catalog and imported card text | Python upgrade values and imported changes where specified | Draw-pile search exposes only the unordered inspected contents, then shuffles. |
| Recursion | Python catalog and imported card text | Python upgrade values and imported changes where specified | Records the chosen Orb type through a suspended Evoke and Channels that type after resolution. |
| Fission | Python catalog and imported card text | Python upgrade values and imported changes where specified | Snapshots the initial Orb count before removal or individual Evokes, then gains Energy and draws. Elixir lets the player select the Evoke order under v2.30 p.16. |
| Amplify | Python catalog and imported card text | Python upgrade values and imported changes where specified | Dark-only Evoke damage, with the one-per-Power term added separately per v2.30 FAQ. Imported text and Python Power destination leave Amplify in play. |
| Consume | Python catalog and imported card text | Python upgrade values and imported changes where specified | Raises the Evoke base magnitude for all three Orb types. Dark also counts this physical Power, as specified in the v2.30 FAQ. |
| Defragment | Python catalog and imported card text | Python upgrade values and imported changes where specified | Raises Lightning damage and Frost Block at end of turn. The upgrade removes Ethereal. |
| StaticDischarge | Python catalog and imported card text | Python upgrade values and imported changes where specified | Raises Lightning passive damage only, by two on upgrade. |
| Electrodynamics | Python catalog and imported card text | Python upgrade values and imported changes where specified | Each Lightning effect chooses one row and includes all Bosses. The modifier is installed before the printed Channel, including any overflow Evokes. See the known gameplay gap for the prior all-row discrepancy. |
| Loop | Python catalog and imported card text | Python upgrade values and imported changes where specified | At end of turn choose Lightning or Frost for an extra passive. A Loop+ repeats that same Orb twice. Separate physical Loops select independently. |
| Storm | Python catalog and imported card text | Python upgrade values and imported changes where specified | Channels one or two Lightning at the next start-of-turn window, one Orb at a time. |
| Fusion | Python catalog and imported card text | Python upgrade values and imported changes where specified | Installs Energy Up for subsequent start-of-turn windows. |
| MachineLearning | Python catalog and imported card text | Python upgrade values and imported changes where specified | Each active Power contributes one draw at start of turn. |
| Equilibrium | Python catalog and imported card text | Python upgrade values and imported changes where specified | End-turn Retain uses the shared optional selection and expires after the current turn. |
| AllForOne | Python catalog and imported card text | Python upgrade values and imported changes where specified | Moves each current fixed-zero discard to hand after the hit. Unplayable Statuses and Curses have no Energy cost under v2.30 (keywords); All for One, Scrape, Claw and Steam Barrier exclude them from zero-cost checks. |
| Scrape | Python catalog and imported card text | Python upgrade values and imported changes where specified | Returns only the topmost discard if its current cost is zero. |
| Claw | Python catalog and imported card text | Python upgrade values and imported changes where specified | The alternate Claw checks the topmost discard and does not use the other Claw variant’s permanent scaling. |
| SteamBarrier | Python catalog and imported card text | Python upgrade values and imported changes where specified | Topmost zero-cost discard adds one Block before the single card modifier. |
| TURBO | Python catalog and imported card text | Python upgrade values and imported changes where specified | Imported card explicitly places the physical Daze into discard. Exhausts itself. |
| Overclock | Python catalog and imported card text | Python upgrade values and imported changes where specified | Draws before putting a physical Daze into discard, per imported text. |
| Recycle | Python catalog and imported card text | Python upgrade values and imported changes where specified | Captures the chosen hand card’s current cost before Exhaust. Fixed costs refund that Energy, while X doubles remaining Energy. Exhausting an Unplayable card yields zero Energy. |
| ClawScaling | Python catalog and imported card text | Python upgrade values and imported changes where specified | The structured Claw trait scales current and later-created Claw copies in this combat. |
| EchoForm | Python catalog and imported card text | Python upgrade values and imported changes where specified | Grants separate Attack or Skill copies beginning next turn. Rulebook v2.30 p.19 supports independent copy targets and one multiplier per card. |
| Heatsinks | Python catalog and imported card text | Python upgrade values and imported changes where specified | Already active Heatsinks draw after a Power finishes. Activation on the physical source’s completion preserves Python’s earlier-trigger snapshot. Official written self-trigger clarification remains pending. |
| CoreSurge | Python catalog and imported card text | Python upgrade values and imported changes where specified | Removes Weak and Vulnerable from one chosen player (all players on upgrade) before the hit. Retain on both versions. |
| Buffer | Python catalog and imported card text | Python upgrade values and imported changes where specified | Uses one charge for each HP loss that would occur after Block and other limits. Rulebook v2.30 p.18 confirms each hit can use a charge separately. The physical source Exhausts when its last charge is used. Multiple active copies follow Python’s oldest-first convention pending an official clarification. |

### Combat item hooks

Combat-active items can install their abilities through the same mechanics
and trigger path as stacked Powers. Projected item abilities do not occupy the
physical Power zone and do not count toward Dark Evoke or Power-based card
discounts. The projection supports full or quantity-based Block and Energy
carryover, a discard exemption, and a consumable lethal revival. Energy
carryover is added to the next turn's grant up to the track limit. When more
than one rule preserves a resource, the greatest retained amount applies.
A lethal revival runs only after Block, the HP-loss cap, and Buffer have
allowed a lethal loss. It restores HP without refunding the loss budget.
Victory resolves the combat-end ability window before turn-independent
combat cleanup. `Spire.PotionInventory`, `Spire.Relic`, and `Spire.RunItems`
provide physical items, activation, and reward decisions for the registered
potion and relic definitions.

### Orb rules and Power evidence

| Entity | Evidence | Port behavior |
| --- | --- | --- |
| Lightning | Defect player board component photo and v2.30 p.16 | One end-of-turn damage and two Evoke damage. Each effect has its own target and follows ordinary damage and Block rules. |
| Frost | Defect player board component photo and v2.30 p.16 | One Block at end of turn and one Block upon Evoke. The card Block bonus does not apply to either. |
| Dark | Defect player board component photo and v2.30 pp.12, 16, 18 | Evoke for three damage plus one per physical Power in play. Evoke modifiers add to the base and leave the per-Power term intact. Powers enter play during cleanup. Dark has no end-of-turn ability. |
| Orb slots and Channel | v2.30 pp.12–13, 16, 19, Defect player board, and photographed base-game components | Defect and Prismatic boards start with three and two empty slots respectively. The Defect’s starting Lightning belongs to Cracked Core’s combat-start ability, pending the relic port. Slots are interchangeable. When a cube is available and all slots are filled, choose one held Orb to Evoke before placing the new Orb. Resolve repeated Channels one at a time. |
| Orb pool and cleanup | v2.30 pp.13, 16, 18–19 and physical component count | The model uses six Lightning, six Frost, and three Dark cubes from the shared pool. Under v2.30 pp. 16 and 18, skip Channel when its color is depleted, including with full slots. Check supply before offering an Evoke, so three held Dark Orbs cannot be cycled with Darkness. Return held Orbs to the pool at combat end. Early box counts support the color limits. The color split in later 55-cube printings remains unconfirmed. |
| Evoke and passive timing | v2.30 pp.12, 16 and Defect player board | Choose an Orb when the rule calls for Evoke. A repeated Evoke removes one Orb, then resolves its effect the stated number of times with independent targets. The player can order Lightning and Frost passives alongside other end-of-turn reactions. |
| `BGAmplifyPower` | Amplify imported text and v2.30 p.18 Dark FAQ | Dark-only Evoke damage bonus. |
| `BGElectroPower` | Electrodynamics imported text, known gameplay gap, and v2.30 pp.15–16 | Lightning passives and Evokes select a row individually and include the Boss. Stacking copies do not multiply the area targeting. |
| `BGLoopPower` | Loop and Loop+ imported text and v2.30 pp.12, 16 | Each physical Loop chooses a Lightning or Frost passive. Loop+ repeats the chosen Orb's effect twice within that card's reaction. |
| `BGOrbEndOfTurnPower` | Defragment imported text and v2.30 p.16 | Increases the end-of-turn magnitude of Orbs that have an end-of-turn effect. |
| `BGOrbEvokePower` | Consume imported text and v2.30 p.18 Dark FAQ | Increases Evoke magnitudes independently of the Dark per-Power term. |
| `BGStaticDischargePower` | Static Discharge imported text and v2.30 p.16 | Adds to Lightning end-of-turn damage only. |
| `BGStormPower` | Storm and Storm+ imported text and v2.30 pp.12, 16, 19 | Each base or upgraded Storm independently Channels its printed count of Lightning at each subsequent start-of-turn window. |
| `BGEnergyUpPower` | Fusion imported text and v2.30 p.12 | Each physical Fusion grants one Energy in the start-of-turn ability window. |
| `BGTemporaryRetainCardsPower` | Equilibrium imported text and v2.30 pp.12, 24 | Optional hand selection takes place before discard and expires that turn. |
| `BoardGame:BGEchoFormPower` | Echo Form imported text and v2.30 p.19 | Installs a fresh Attack or Skill repetition grant at start of turn. |
| `BoardGame:BGBufferPower` | Buffer imported text and v2.30 p.18 | The finite HP-loss guard is attached to its physical Buffer card and Exhausts that source at depletion. |
| Machine Learning and Heatsink | Imported Power card text and v2.30 p.12 | Machine Learning draws in the start-ability window, after the round's normal draw. Heatsink counts the Powers installed before the triggering card began resolving, following the Python timing convention pending a written ruling. |
| `BGOrbWalkerPower` | Python enemy Power metadata | This inventory name describes the Orb Walker enemy's Strength gain. Its effect does not access the Defect Orb system. |

Sources include the [v2.30 reprint rulebook and printed FAQ](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf),
the [publisher's Defect component photo](https://contentiongames.myshopify.com/products/slay-the-spire-the-board-game-collectors-edition),
the [photographed component count](https://boardgamegeek.com/image/8229378/slay-the-spire-the-board-game),
and the [publisher update on later cube totals](https://gamefound.com/en/projects/contention-games/slay-the-spire-the-board-game---downfall/updates/4).
The Python starter relic reference and the printed character-board material
identify the starting Lightning. Python definitions supply values where an
independent printed card check remains pending. Shared card rulings and
published clarifications take precedence when they conflict with a source
transition.

The registry check covers 62 Defect card families and 124 definitions,
including the two distinct Claw families. The Orb fixture records 168 plays or legality
checks against Elixir, including X values, public piles, observed resource
changes, and unchanged RNG where the play involves no chance. Native rule
tests cover changes in shared timing, selectable overflow, independent
targets, finite supply, worker exchange, and preview privacy.

Written clarification is still needed for multiple active Buffers competing
to prevent the same HP loss and whether newly played Heatsinks should draw from
its own play. The current behavior follows the Python source for both. The
existing single-player Combat interface leaves Leap's optional multiplayer row
switch outside runtime coverage. Printed numeric and rarity checks remain
pending where the catalog table cites Python or imported text alone.

### Potions

The [v2.30 base-game reprint rulebook and FAQ](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
covers one to four players. The frozen Python combat scope schedules one player.
Use and capacity follow pp. 8, 12 and 20. Potions are consumed as their effects
begin and the Ascension 4 limit is two instead of three. Combat can receive the remaining ordered potion deck through
`Combat.new/6` or `PotionInventory.put_deck/2`. The catalog helper builds the
29-copy deck with a separate seed. Used, skipped, and discarded copies return
to the bottom, per p. 8. The run item interface supports applicable outside-combat uses and Event dice.

| Entity | Evidence | Port behavior |
| --- | --- | --- |
| Ancient Potion | Imported text and Python definition | Removes all Weak and Vulnerable from the user. |
| Block Potion | Imported target, Python magnitude, and v2.30 targeting rules | Two Block to a living player, with the sole recipient selected automatically. The board's 20-Block limit applies, correcting the Python potion transition at 19 Block. |
| Blood Potion | Imported text, Python definition, and v2.30 p. 8 | Heals two HP, capped at maximum. Can be used through the run item interface outside combat. |
| Energy Potion | Python definition, v2.30 Energy cap | Grants two Energy. Fresh printed value remains unchecked. |
| Fear Potion | Imported icon, Python definition, and v2.30 status rules | Applies one Vulnerable to a chosen enemy, using the shared token cap. |
| Fire Potion | Python definition, v2.30 damage rules | Deals four non-Attack damage to a chosen enemy. Fresh printed value remains unchecked. |
| Swift Potion | Python definition, v2.30 draw rules | Draws three cards, stopping preview before hidden draws. Fresh printed value remains unchecked. |
| Weak Potion | Imported icons and Python definition | Applies two Weak to a chosen enemy, using the shared token cap. |
| Attack Potion | Imported text, Python definition, and v2.30 p. 19 | Grants one extra play of the next eligible Attack this turn. |
| Skill Potion | Imported text, Python definition, and explicit v2.30 FAQ | Grants one extra play of the next eligible Skill this turn. Repeated drinks reserve one charge per qualifying card. |
| Fairy in a Bottle | Imported text, Python definition, and known gameplay gaps | Consumes one potion on lethal damage or direct HP loss and restores HP to two, including Event costs. The imported wording applies whenever the player would die. Python run-layer HP loss bypassed the potion. |
| Ghost in a Jar | Imported text, Python definition, and known gameplay gaps | Shares the total HP-loss cap, including prior loss this round. Protection survives the enemy phase and expires at the next turn start. |
| Elixir | Imported text and Python definition | Selects up to three held copies, then Exhausts the selection together. |
| Explosive Potion | Imported row target and prior printed correction in the known gameplay gaps | Two non-Attack damage to one chosen row using the shared row rule. |
| Liquid Memories | Python definition and physical per-copy cost waiver | Brings one discard to hand and waives its cost until used or turn end. Fresh printed wording remains unchecked. |
| Snecko Oil | Imported draw-before-Daze order, Python magnitudes, and v2.30 p. 24 Daze rules | Draws five before adding up to two physical Dazes to the draw top. Fresh printed magnitudes remain unchecked. |
| Steroid Potion | Imported Flex Potion text and Python definition | Uses the same temporary Strength program as Flex. The deferred reduction is limited to the actual gain. |
| Cunning Potion | Imported text, Python virtual Attacks and known gameplay gaps | Three separate one-damage Attacks with independent targets and reactions between Attacks. No Shiv token is spent. Conclusion's interaction with these non-card Attacks remains unresolved. |
| Gambler's Brew | Imported text and v2.30 pp. 8, 12 | Selects a face in the shared pre-lock window. The tentative face can be revised or abandoned before the choice is committed and its potion consumed. Also works in the run item Event die window. |
| Distilled Chaos | Imported text, prior known gap, and v2.30 p. 18 FAQ | Draws three, then lets the player choose and attempt each free play as the preceding play resolves. Uses the shared Unplayable cleanup rules. |
| Entropic Brew | Imported text, Python definition, and v2.30 p. 8 | Reveals two physical potions. Each can be claimed or skipped, and at capacity the player can use or discard an owned potion first. This follows the printed reward choice over Python’s automatic claim when space is available. |

### Relics

Combat timing follows the [v2.30 reprint rulebook and FAQ](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
(pp. 12–13, 19). Combat uses the frozen solo Python inventory. Relic combat
abilities share the same typed rules and counters as card abilities. Fresh
printed values remain unchecked wherever the evidence column lists only Python
and imported text.

| Entity | Evidence | Port behavior |
| --- | --- | --- |
| Anchor | Python and imported text | Gains two Block in the first start-of-turn ability window. |
| Bag of Preparation | Python and imported text | Draws two in the first start-of-turn ability window, after normal draw. |
| Bird-Faced Urn | Python, imported text, and known Juggernaut interaction | Grants one Block when a physical Power finishes. |
| Black Blood | Python and imported text | Heals two in the combat-end window. |
| Blood Vial | Python and imported text | Heals one at combat start. |
| Burning Blood | Python and imported text | Heals one in the combat-end window. |
| Lantern | Python and imported text | Gains one Energy in the first start-of-turn ability window. |
| Ring of the Snake | Python and imported text | Draws two at combat start after the ordinary draw. |
| Orichalcum | Python and imported text | Gains one Block at end of turn if Block is still zero when the ability resolves. |
| Red Skull | Python and imported text | Gains one Strength on the first draw-pile reshuffle. The initial combat setup shuffle is excluded. |
| Captain's Wheel | Python and imported text | Face 3 grants three Block. |
| Horn Cleat | Python and imported text | Faces 1–2 grant one Block. |
| Ink Bottle | Python and imported text | Faces 5–6 draw one. |
| Oddly Smooth Stone | Python and imported text | Face 4 grants two Block to any player. |
| Pen Nib | Python and imported text | Face 5 applies one Vulnerable to a chosen enemy. |
| Pocketwatch | Python and imported text | Face 3 draws three. |
| Red Mask | Python and imported text | Faces 5–6 apply one Weak to a chosen enemy. |
| Sundial | Python and imported text | Face 2 grants two Energy. |
| The Boot | Python and imported text | Faces 4–6 deal one non-Attack damage to a chosen enemy. |
| Mercury Hourglass | Imported text and previously checked row wording in known gameplay gaps | Faces 1–2 deal one non-Attack damage to a chosen row, including the Boss. |
| Stone Calendar | Python and imported text | Face 4 deals four non-Attack damage to a chosen enemy. |
| Tungsten Rod | Imported text and previously checked solo value in known gameplay gaps | Face 5 grants three Block in solo combat. With multiple player actors, grants one Block to each living player. The combat scheduler remains solo. |
| Vajra | Python and imported text | Face 2 grants one temporary Strength using the shared Strength rule. |
| Happy Flower | Printed illustration in official v2.30 p. 12, Python, and imported text | Faces 3–4 grant one Energy. |
| Duality | Python and imported text | Face 2 grants two Block, and face 4 deals two non-Attack damage to a chosen enemy. |
| Gremlin Horn | Python and imported text | Face 4 draws one, and face 5 grants one Energy. |
| Incense Burner | Python, imported text, and shared HP-loss cap evidence | Face 6 applies the round-long one-HP-loss cap. |
| Necronomicon | Python, imported text, and v2.30 p. 19 copy rules | Face 1 grants a copy of the owner's next eligible Attack that turn. |
| Snecko Eye | Python, imported text, and v2.30 p. 24 Daze rules | Faces 1–2 draw two, faces 3–4 grant one Energy, and faces 5–6 place one available physical Daze on the draw top. |
| Blue Candle | Python and imported text | Once per combat, simultaneously Exhausts up to two held copies. |
| Centennial Puzzle | Python, imported text, and previously checked wording in known gameplay gaps | Draws three once per combat after any qualifying HP loss in that combat. |
| Dead Branch | Python and imported text | Draws once per combat, based on the currently Exhausted physical copies. |
| Golden Eye | Python and imported text | Scries three once per combat. |
| Holy Water | Python and imported text | Grants one Energy per activation, twice per combat. |
| Mummified Hand | Python and imported text | Grants two Energy once per combat after a Power is played that turn. |
| Ninja Scroll | Python and imported text | Once per combat, resolves two independent non-card Shiv Attacks with the same timing as Cunning Potion. |
| Runic Pyramid | Python and imported text | Once per combat, grants an end-of-turn choice to Retain any number of held copies. |
| Self-Forming Clay | Python, imported text, and previously checked wording in known gameplay gaps | Grants three Block once per combat after any qualifying HP loss in that combat. |
| Ice Cream | Python and imported text | Preserves leftover Energy at turn reset, up to the six-Energy track limit. |
| Cracked Core | Imported start-of-combat wording and v2.30 pp. 12, 16 | Channels one Lightning in the first start-of-turn ability window. Python channels before the first draw. |
| Frozen Core | Imported end-of-turn text conflicts with Python's two-Block Metallicize | Uses the imported one-Block value provisionally. Printed magnitude across editions remains unresolved. |
| Du-Vu Doll | Python and imported text | A Curse draw grants temporary Strength, using the shared drawn-card trait and expiry. |
| Mutagenic Strength | Python and imported text | Grants one temporary Strength at combat start. |
| Meat on the Bone | Python, imported text, and v2.30 combat-end timing | Heals to four if below four when resolved. The combat-end abilities share a window, so other healing can change whether this effect applies. |
| The Abacus | Imported adjustment and official v2.30 p. 18 Event FAQ | Once per room, increase the tentative face by one, wrapping six to one. Available in combat and in the run item Event die window. |
| Toolbox | Imported adjustment and official v2.30 p. 18 Event FAQ | Once per room, decrease the tentative face by one, wrapping one to six. Available in combat and in the run item Event die window. |
| Gambling Chip | Printed illustration in official v2.30 p. 19 and imported text | Rerolls once per room before lock. Preview stops before the random result. Available in combat and in the run item Event die window. |
| Strike Dummy | Python and imported text | Adds one damage to starter Strikes using the shared trait. |
| White Beast Statue | Python, imported text, and v2.30 p. 8 | Offers a physical potion on victory. Use or discard an owned potion during an open reward window as applicable. |
| Loaded Die | Official v2.30 p. 7 component and FAQ, Python and imported die faces | The printed card on pp. 5 and 7 shows one Block on faces 4–5. On face 6 choose an owned die relic ability, including the Loaded Die’s Block. Tests cover both printed triggers and the copy choice. |
| Dolly’s Mirror | Python and imported text | Face 1 selects an owned die ability in solo play. With no eligible target the effect ends. Whether a copier can itself be copied remains unresolved. |
| Nilry’s Codex | Python and imported text | Face 2 draws one. Face 4 chooses an ability that can trigger on face 2, including its own draw. Resolves in the start window before manual plays. |
| Charon's Ashes | Imported optional Exhaust wording, Python magnitude, and v2.30 die timing | On face 1 or 2, optionally Exhaust one held card before choosing an enemy for two non-Attack damage. The start-window decision replaces Python’s separate activation window. |
| Akabeko | Python, imported one-Attack wording, and v2.30 p. 19 copy rules | Once per combat, adds one damage to each hit of the next Attack. The first completed Attack consumes it, including the first copy in a replay. |
| Calipers | Imported next-turn wording and Python definition | Once per combat, preserve the Block left after enemy actions across the next reset. The grant expires after that reset. |
| Golden Idol | Imported text and Python definition | Gains one Gold at the end of won combat, subject to Gold restrictions. |
| Ring of the Serpent | Imported text and Python definition | Increases the ordinary draw by one each turn. |
| Miracles | Official v2.30 pp. 16–17 and Python Watcher starting relic | Starts combat with one Miracle when equipped on the starting Watcher. Uses the shared capacity, token action and payment rules. |
| Shiv board | Official v2.30 pp. 16–17 and Python Silent reference relic | Describes the shared Shiv token and Attack rules. Starts with zero tokens. |
| Prismatic Shard | Official v2.30 p. 19 and Python definition | Equips the two-slot Orb board when the owner has no Orb board. The Defect keeps its native slots. Note for Yourself grants the Shard on acquiring a foreign card that grants Stance or Orb abilities. |
| Coffee Dripper | Python and imported text | Adds one Energy in the start-of-turn ability window and blocks the Rest action. |
| Cursed Key | Python and imported text | Adds one Energy at start of turn. Equipping draws two physical Curses unless blocked. |
| Ectoplasm | Python, imported text, and known gameplay gaps | Adds one Energy at start of turn and blocks Gold gain. Availability after Act I remains unresolved. |
| Fusion Hammer | Python and imported text | Adds one Energy at start of turn and blocks the Smith action. |
| Mark of Pain | Python sets maximum HP to six. Imported text describes HP being capped at six | Applies the Python maximum-HP interpretation provisionally and adds one Energy at start of turn. The distinction when maximum HP changes remains unresolved. |
| Sozu | Python and imported text | Adds one Energy at start of turn and blocks new potion gains, including Entropic Brew and White Beast Statue draws. Already owned potions remain usable. |
| Discarded Hallway Event | Frozen Python inventory marker | Represents a historical display marker with no effect or equipment slot. |
| Discarded Merchant Event | Frozen Python inventory marker | Represents a historical display marker with no effect or equipment slot. |
| Discarded Old Coin | Frozen Python inventory marker | Represents the historical Merchant discard. The physical rule redraws and grants no marker. |
| Astrolabe | Imported text and known gameplay gaps | Immediately upgrades three eligible master-deck copies and is consumed. |
| Empty Cage | Imported text and known gameplay gaps | Immediately removes up to two purgeable, unbottled copies and is consumed. |
| Enchiridion | Imported text and known gameplay gaps | Reveals five cards from the supplied rare deck and requires one claim if available. |
| Orrery | Imported four-pack text and prior Python correction | Reveals four normal packs sequentially and is consumed. Each pack can be skipped. |
| Pandora's Box | Imported text and known gameplay gaps | Transforms up to the available three eligible non-Curse, unbottled copies using physical rewards, then is consumed. |
| Old Coin | Imported text and known gameplay gaps, rulebook p. 8 for discards | Grants ten Gold and is consumed when equipped. Merchant and Courier draws set it aside for the current offer and return it to the bottom of the deck. |
| Peace Pipe | Imported text and known gameplay gaps | Adds an optional removal decision after a Rest. |
| Regal Pillow | Python and imported text | Adds three HP of healing after a Rest, subject to the shared maximum. |
| Ssserpent Head | Python and imported text | Grants two Gold when the run scheduler opens an eligible Event room. |
| Omamori | Python and imported text | Prevents Curse acquisition through shared run gain rules. |
| Wrist Blade | Imported text, known gameplay gaps, and explicit v2.30 p. 18 FAQ | Adds one to each hit of a fixed-zero Attack or Shiv. A replay uses the original Attack’s effective cost. X remains distinct even when paid with zero Energy. |
| War Paint | Python and imported text | Outside combat, upgrades the first eligible starter Defend and offers one other eligible Skill upgrade, then is consumed. |
| Whetstone | Python and imported text | Outside combat, upgrades the first eligible starter Strike and offers one other eligible Attack upgrade, then is consumed. |
| Molten Egg | Python and imported text | Upgrades three otherwise unupgraded Attack gains. Already upgraded rewards spend no charge. See the late-Act Elite note below. |
| Toxic Egg | Python and imported text | Upgrades three otherwise unupgraded Skill gains. Already upgraded rewards spend no charge. See the late-Act Elite note below. |
| Wing Boots | Python, imported text, and v2.30 p. 9 movement rule | Spends one of three charges when the map scheduler authorizes a next-floor move across an unconnected path. |
| Secret Portal | Python and imported text | Offers a jump to a higher room supplied by the map scheduler. |
| Calling Bell | Python, imported text, and v2.30 relic reward rules | Opens three physical relic rewards before drawing a Curse. Acquisition effects resolve before the next reward; the Bell is consumed. |
| Tiny House | Imported text and known gameplay gaps | Offers one normal pack, one potion, three Gold, and one optional upgrade. It is consumed on equip. |
| The Courier | Imported text, Python purchase path, and v2.30 pp. 8, 12, 19 | Once per combat during play, suspend combat to reveal one physical Potion or Relic for purchase or discard. Old Coin is replaced. Combat resumes with purchase effects, Gold and potion inventory carried forward. |


The frozen inventory includes 21 potion definitions and 89 relic records. Three
relic records are historical markers and have no executable effect. The
shared and Boss relic decks hold 58 and 20 physical copies, respectively.
The deck helpers use the frozen Python deck order with independent seeds and
the shared replay generator checks three seed-to-deck permutations. Remaining
individual prices and payment eligibility come from Python and still need
printed verification. Happy Flower’s printed 6-Gold price is visible in the
rulebook illustration.

Use `Spire.PotionInventory.for_ascension/2` for the initial potion inventory,
`Spire.Combat.new/6` with `:relics` and `:potion_deck` for stand-alone combat,
or the `Spire.RunItems` interface to carry the physical inventories and Gold
between fights. The Courier returns a typed request. Open it with `RunItems.open_combat_item/2`, resolve choices through
`RunItems.combat_item_actions/2` and `RunItems.step_combat_item/3`, then call
`RunItems.resume_combat_item/2`. The full event, campfire, and map schedule
supply room boundaries and eligible destinations to the item interface.
`Spire.Codec` uses the same development version for item rules, trusted run
snapshots, combat, and actions. The observation APIs omit hidden deck order.

Open evidence questions include Frozen Core’s one- versus two-Block value,
whether Mark of Pain imposes a cap or sets maximum HP, whether Ectoplasm
can be offered after Act I, and how to order or restrict copied copier
abilities. The Cunning Potion interaction with Conclusion remains unresolved. The Egg hooks treat
upgraded rewards as already upgraded, per v2.30 p. 8. When a late-Act Elite
grants a normal reward, whether the Egg may upgrade it for free remains
unchecked in the printed rules. Below-cap Entropic Brew offers can be
skipped, consistent with the written potion reward rule. Multiplayer run trading is outside this item interface. During a Courier purchase, the handoff accepts combat potion plays and their
target choices when clearing space for the new potion.

## Rulebook v2.30 audit rulings

- Declared Attacks with zero hits consume the applicable Weak and Vulnerable
  tokens under the literal timing on p. 24.
- Enemy Strength is capped at 8, as shown in the p. 24 keyword reference.
- The solo `:use_miracle` decision is available during play and remains legal
  at 6 Energy. The token is spent and the Energy track stays at 6.
- Draw and shuffle reactions from the opening draw resolve before the die is
  rolled. Wrath queues one blockable damage in the selectable end-turn
  ability window. Temporary Retain leaves Ethereal active. Dark Embrace’s
  end-turn draw protection follows the p. 18 FAQ.
- Miracle gains stop at five and Gold gains at 70. A full Orb board evokes
  before checking the cube supply (pp. 16–18).

## Enemies and encounters

| Scope | Sources | Verification and qualifications |
| --- | --- | --- |
| Shared enemy action order | Official v2.30 pp. 11 and 13 | Combat derives top-to-bottom row order from the visible layout, uses supplied left-to-right placement within each row, and runs delayed actions before the Bosses. Bosses act left to right after ordinary enemies and delayed actions. |
| Shared enemy setup effects | Official v2.30 pp. 10–11 setup abilities, Python `EnemyDefinition.prebattle_effects` | Each enemy runs its typed setup program under its own actor binding before the first round. Covered with two instances and a combat worker round trip. |
| Enemy Barricade | Official v2.30 p. 13 ordinary Block reset and p. 18 card-text precedence; imported Spheric Guardian Barricade text; Python `GAIN_BARRICADE` | Reuses typed Block retention. Tests contrast retained and ordinary enemy Block through setup, worker exchange, and the enemy reset. |
| Enemy party targeting | Official v2.30 pp. 13–15 distinguish row and area targeting; Python `Target.ALL_PLAYERS` | Definitions and combat worker exchange preserve the all-player binding. Intent queries and execution resolve it against the single player supported by this port. |
| Shared encounter placement | Official v2.30 pp. 10–11 and 13; Python `EncounterDefinition` row slots | Native encounter construction installs distinct enemy instances in Combat even when slots share the same immutable definition. Tested through standard combat actions and worker exchange. |
| Enemy status-card acquisition | Official v2.30 p. 24 Daze, Ethereal and Status rules; Python named enemy status actions | A physical copy acquired from supply installs its intrinsic abilities immediately. This lets acquired Daze and Burn behave correctly during the next discard window without requiring a card play to refresh abilities. |
| Exordium batch (36 variants) | Python Acid Slime, Blue/Red Slaver, Fat/Sneaky Gremlin, Gremlin Wizard, Jaw Worm, Lagavulin A1/A12, Sentry, Spike Slime and Hexaghost definitions; imported bestiary; official v2.30 pp. 13–14 and 24 | Solo replays compare simultaneous die results, intents, HP, statuses and card zones. Printed variant values and encounter assignments still need physical-card confirmation. Base Lagavulin's opening wake behavior is verified below. |
| City batch (13 variants) | Python Chosen, Healer, Taskmaster, Snake Plant, Serpent (registered summon), Spheric Guardian and Torch Head definitions; imported bestiary; official v2.30 pp. 13–14 and 24 | Solo replays include enemy Block retention and party-scoped status acquisition. The summoned Bronze Orb's targeting and status discrepancy are recorded below. |
| Beyond batch (9 variants) | Python Awakened One phase two, Donu, Deca, Maw and Repulsor definitions; imported bestiary; official v2.30 pp. 13–14 and 24 | Maw applies the opening Vulnerable to both hits of the following bite per the official multi-hit rule. Base Slam remains a source discrepancy: Python uses six damage and the imported text shows eight. Confirm the value on a printed non-Ascension card. Special activation/replacement behavior for the Awakened One is separate. |
| Shared encounter variant draws | Python `EnemyVariantPoolDefinition` and run shuffle/refill; official v2.30 pp. 5 and 10 distinguish selecting Summons from shuffling encounter decks | Python's shuffled variant pool is retained as a source convention. The pool consumes variants without replacement across encounters, carries separate RNG, and refills only after exhaustion. |
| Encounter lineups and Ascension | Frozen Python inventory and rulebook v2.30 pp. 10–13 and 20 | Tests verify 64 base lineups and 308 generated cases at Ascension 0–13. A2 keeps the A1 Taskmaster. Deca and Donu are both Bosses in all rows, and Deca attacks before Donu on turn one. The A7 City Fungi Beast and Sentry and the Beyond Spheric Guardian are already registered in the A7 replacement lineups. Tests also verify the two distinct Spikers in the harder Exploder lineup. |
| Gremlin Nob Enraged (`BGAnger`) | Official v2.30 p. 10 Gremlin Nob illustration and p. 24 damage/Block rules; Python Anger trigger | Typed player Skill callback deals blockable damage to the player who played the Skill. Test covers actor binding, an Attack that generates no reaction, and worker exchange with a pending Skill reaction. |
| Orb Walker Strength (`BGOrbWalkerPower`) | Imported Orb Walker actions show Strength on both faces; Python splits the shared post-action token into a Power | Owner-bound enemy-turn-end trigger applies the shared token after damage and status acquisition. Verified across two enemy owners. Fresh printed values remain pending. |
| Byrd Flying (`BGFlight`) | Imported Byrd Flying text limits each hit; official v2.30 pp. 14 and 24 define grouped hits, modifiers and Block; Python Flight | Typed incoming hit cap applies after Strength and Vulnerable and before Block on every hit, with direct damage unaffected. Verified after worker exchange. The exact physical timing with Byrd Block still needs printed clarification if separate from the general damage sequence. |
| Fungi Beast Spore Cloud (`BGSpore Cloud`) | Imported on-death Vulnerable text; official v2.30 pp. 13 and 15 on immediate victory and enemy row effects; Python same-row solo approximation | Owner defeat targets the solo player only if another enemy remains. The test covers both outcomes and worker exchange. Multiplayer row targeting remains a known gap. |
| Cultist Ritual | Imported Cultist action lists one hit then one Strength each turn; official v2.30 pp. 13–14 defines single actions and effect order; Python uses explicit opening Strength then the Ritual counter | The shared Strength trigger runs after the hit on every action. Combat replay verifies the opening hit and the increase on the next action. |
| Cultist, Gremlin Nob, Byrd, Fungi Beast and Orb Walker (13 variants) | Python named definitions, imported bestiary, and the Power-specific evidence above | 39 named replays verify HP, declared hit counts, die selection, status cards and end-of-action Strength. Some triggered cases require separate incoming-damage and defeat tests, recorded in the Power rows above. |
| Giant Head Slow (`BGSlowPower`) | Imported Giant Head Slow text and Python incoming bonus; official v2.30 pp. 14 and 24 individual hit modifiers | Applies the target's bonus to each hit before Vulnerable and Weak and leaves non-hit damage unchanged. Verified with a two-hit action, direct damage and worker exchange. |
| Shared hit HP-loss reactions | Official v2.30 pp. 14 and 24 distinguish hits, Block and HP loss; Python tracks attack HP loss and HP damage dealt separately | Actual hit HP loss is observable as source/recipient facts derived from the resolver. Fully blocked hits and direct damage emit neither hit HP-loss fact. |
| Book of Stabbing Painful Stabs | Imported Book of Stabbing HP-loss and Daze text; official v2.30 p. 24 Daze supply and Block rules; Python HP-damage-dealt trigger | Actual HP loss across an attack adds one physical Daze to the victim's draw pile. The imported text describes a single post-attack trigger. Python suppressed Painful Stabs on the first hit of a double stab instead of grouping unblocked damage across the action. The test covers a blocked hit, two unblocked hits, one Daze and worker exchange. |
| Angry Gremlin Angry | Imported Angry Gremlin text, Python inline `Angry`, and official v2.30 pp. 14 and 24 hit and Strength rules | Owner-bound Strength gain responds to surviving hit HP loss. Focused tests cover fully blocked, surviving and lethal hits. Fresh printed trigger wording remains pending. |
| Louse Curl Up | Imported Green and Red Louse text includes non-Attack damage and two Block; official v2.30 p. 24 distinguishes damage and direct HP loss | Consumes the Power on the first surviving damage that costs HP and immediately grants Block, before a later hit resolves. Tested with a three-hit attack, direct damage, direct HP loss, and worker exchange. |
| Angry Gremlin, Louse, Book of Stabbing and Giant Head (14 variants) | Python variants, imported bestiary, and the Power-specific evidence above | Named combat replays include stronger and reordered Ascension actions. Incoming damage and Power interactions have separate focused tests. The two test Louse variants retain their frozen fixture-only identities. |
| Shared summoned enemy lifecycle | Official v2.30 pp. 10–11 and p. 18 Summon selection, placement and persistence; Python summon rosters and pending action ordering | A typed summon creates distinct actor/intent state, applies its own setup, and enters the next enemy action order. Variant draws are concealed in previews and deterministic in worker exchange. The death-triggered arrivals and Regrow entries below cover the separate revival timing. |
| Shared target relationships for enemy effects | Python Bronze Orb `SUMMONER` and allied targets; official v2.30 pp. 10–11 Summon placement; imported Bronze Orb protection action | Selection follows the actual living summoner and supports all other living enemies. A missing or defeated summoner yields an empty target set. Printed Bronze Orb behavior after its summoner is defeated remains unresolved. |
| Shared living-summon intent branch | Python scripted summon conditions; imported Reptomancer action text | Uses a typed, owner-relative count of living summons after the action. Verified across the surviving and defeated outcomes and pattern worker exchange. |
| Returned Daze worker checkpoint | Official v2.30 p. 24 physical Daze return and Exhaust behavior | Returning a copy to supply retires its copy-bound callbacks after capturing any generated events. A full combat snapshot round-trips exactly after a summoned enemy's acquired Daze exhausts. |
| Acid Slime, Bronze Automaton and Orbs, Gremlin teams and Leader, Collector, and Reptomancer and Daggers (19 variants) | Python frozen definitions; imported bestiary; official v2.30 pp. 10–13 placement and setup | Named replays check summon counts, timing, alive state and full worker exchange. Collector HP expectations account for Torch Heads acting before the Boss grants Strength. Large Acid Slime schedules its summon at the next round's start per imported text. Randomized variants compare source summon checkpoints without claiming identical draws. Bronze Orb's D action remains on the Python Daze behavior pending confirmation against the imported Weak icon. Source summons with fixed slots honor the population cap; replacements have fresh immutable actor IDs. |
| Heart Invincible (`BGInvinciblePower`) | Imported Heart text gives the 50/60 HP floors per player and prevents Weak. Python uses a cumulative HP damage budget. Official v2.30 p. 24 distinguishes Block, damage and HP loss. | A typed party-size HP floor restricts direct HP loss and damage after Block. Separate Weak prevention stays active until removal. Covered with two players, repeat loss and worker exchange, independently of the solo encounter. |
| Shared enemy-action countdowns | Python Intangible, Explosive and Fading expiry references; official v2.30 p. 13 sequential enemy actions | Each countdown decrements after the owner's completed action and action-end reactions. An optional structured expiry body runs when its last count is consumed. Covered through distinct enemy owners and a mid-countdown worker exchange. |
| Nemesis Intangible (`BGIntangibleEnemy`) | Imported Nemesis actions mark immunity on the slash and scythe and explicitly prevent HP loss. Python reapplies after every move. | Immunity starts with the marked locked intent and expires after that action. Tests cover both damage and direct loss at partial HP. Fresh printed confirmation of the marked timing and Block interaction remains pending. |
| Transient Shift (`BGShiftingPower`) | Imported Transient text says HP loss; Python only responds to damage HP loss. Official v2.30 p. 24 distinguishes the two. | Grants the solo row player Block equal to actual owner HP loss, including direct loss. Tests cover Block absorption, another enemy's loss and direct owner loss. |
| Exploder Explosive | Imported third action is an area hit followed by self-defeat. Python tracks a three-action countdown and defeats the enemy in its final move. | The shared countdown executes a typed defeat after the final action. Test verifies that the last hit resolves before defeat and victory. |
| Transient Fading | Imported Transient text instructs defeat after its fourth attack; Python Fading countdown | Uses the same typed expiry and defeat lifecycle as other enemy countdowns. Verified independently from three-action Explosive behavior. |
| Heart Beat of Death (`BGBeatOfDeathPower`) | Imported Heart text puts damage at end of turn; official v2.30 pp. 12–13 defines this as a Player Turn window. Python applies damage on the Heart's enemy turn. | Blockable damage triggers at player end of turn. Verified with retained Block, stack cap and an enemy action that does not trigger it. Fresh printed cap values remain pending. |
| Exploder, Transient, Nemesis and Corrupt Heart (7 variants) | Python frozen definitions, imported bestiary and the listed Power evidence | Named replays cover declared actions, physical statuses, countdown defeat, and the Heart's opening cycle. Nemesis protection follows its marked action text. The Heart uses a live HP floor instead of Python's budget. Full timing and numerical evidence is noted in the associated Power rows. |
| Shared next-round death arrivals | Official v2.30 p. 13 exceptions to immediate victory; imported Slime Boss Split and Awakened One Awaken text | Defeat queues typed summons without resolving hidden draws. The queue keeps combat open and executes before next-round draw. Tests cover the dead owner's skipped action, a chance boundary, full worker restore and the successor's first attack. |
| Face-down Boss successor | Official v2.30 p. 11 Boss layout; imported Awakened One Phase 2 text and frozen hidden-summon metadata | Preview stops at a concealed successor before revelation. The actual arrival inherits the former Boss's row coverage and action order. Trusted workers preserve the hidden definition. |
| Awakened One Curiosity (`BGCuriosityPower`) | Imported Awakened One text reads the hit recipient's Powers in play; Python same solo resource | A typed target-relative hit modifier reads live Powers before Weak and Vulnerable. Verified with two targets holding different counts and with a two-hit action after worker exchange. |
| Summon-specific arrival effects | Imported Ascension 10 Slime Boss split Strength and Python `on_summon_effects` | A summon may apply an ordered typed effect to each new actor after that actor's own setup. The owner's actor and immutable roster definition are unchanged. Tested with two independent Strength grants and worker exchange. |
| Defeated enemy Power cleanup | Official v2.30 p. 13 defeat and token cleanup; Python Awakened One first-defeat cleanup | Captures legitimate on-death reactions before removing the defeated enemy's live Power sources. Tests check that Spore Cloud still resolves with a living enemy present and that the defeated owner has no live sources. |
| Most Powers in play quantity | Imported Ascension 10 Awakened One Rebirth text | A structured count selects the live party maximum. Tested across unequal individual counts and worker exchange. |
| Awakened One and Phase 2 (4 variants, including Unawakened) | Python frozen variants; imported Curiosity, Awaken, Rebirth and Void text; official v2.30 pp. 11 and 13 Boss placement and victory timing | Defeat clears the old Powers and reserves the hidden successor for next-round reveal. A10 gains Strength from the party maximum, subject to the shared printed Strength cap. Source replay plus a lethal-transition test verify reveal timing, new Boss layout and damage. |
| Slime Boss Split (base and A10) | Imported split orders Large, Acid and Spike Slimes at the start of the following round; official v2.30 p. 13 keeps combat open for death summons; Python frozen rosters and A10 Strength | Named action replays plus a lethal transition verify each ordered summon, deferred reveal, and two A10 Strength on the Large Slime. The same hit qualifies as defeat under the imported on-death wording. Python withholds kill rewards during its pending split, so printed Feed/Sunder timing remains an open clarification. |
| Shared first-lethal recovery and intent change | Imported Champ Anger and Time Eater Haste text; official v2.30 pp. 13 and 15 distinguishes defeat and mode changes | One-use recovery restores typed HP and applies immediate Strength, token cleanup and script position as configured. Tested with an actual card play, live next intent, preserved combat, worker exchange and a subsequent ordinary defeat. |
| Champ Anger (`BGChampPhase2WarningPower`) | Imported Champ Anger and Fury A, Python first defeat | The first zero HP heals 40 per player and selects Fury A immediately. The later Fury A action removes Weak/Vulnerable. The power test verifies party-size healing and token retention until that action. |
| Time Eater Haste (`BGTimeEaterPhase2WarningPower`) | Imported Time Eater Haste describes 30/32 HP per player, one Strength and removal of Weak/Vulnerable; Python first defeat | Immediate recovery keeps the current scripted action. Test covers all resources and one-use consumption. |
| Champ, Time Eater and base Lagavulin (5 variants) | Python named definitions and imported numbered actions, recovery texts and Time Warp limits; official v2.30 pp. 13–15 | Named action replays plus focused recovery and existing Time Warp tests. Lagavulin's first script position stays idle and exposes whether it is asleep or stunned. |
| Darkling Regrow (`BGRegrowPower`) | Imported Regrow text specifies four HP at the next round's start; Python requires a surviving Darkling | A defeated member revives only while its own cohort survives. Revival restores the original action track without prior tokens. Test covers both revival and total cohort defeat with an unrelated enemy still alive. |
| Enemy escape and Thievery (`BGThieveryPower`) | Imported Looter and Mugger text says the row loses two Gold on escape and rewards remain; official v2.30 p. 13 ends combat when all enemies die or leave | Escapes remove enemies without death or HP-loss facts, charging live Gold up to what the row player has. Focused tests cover empty, partial and full Gold, victory, and worker exchange. |
| Darkling, Looter and Mugger (8 variants) | Python frozen definitions and imported action texts; official v2.30 pp. 13–14 | Darkling replays cover the three die maps and the frozen alternating variant. Thief replays cover attacks, the actual escape decision boundary, visible Gold and worker exchange. |
| Snecko Confusion (`BGConfusion`) | Imported Snecko text says the first card played in its row costs the Confused value. Python also sets X to that value. | A typed card-play rule replaces the first cost and is consumed when that card starts. The same price gates the action and pays for it. Existing explicit free-play grants take precedence. The imported wording leaves interaction with free-play grants unresolved, and Python retains the Energy gate in some free-play cases. |
| Snecko | Imported die actions and first-card wording; Python frozen definition; official v2.30 pp. 12–14 | Named replays verify the die attacks. A focused combat test verifies that the locked die sets the new Confused value before play even when the prior round's value went unused. |
| Guardian Sharp Hide (`Sharp Hide`) | Imported Sharp Hide text applies after any Attack during Defensive Mode; Python inline attack trigger; official v2.30 p. 15 Guardian example | Typed post-Attack trigger deals one blockable damage to the player who attacked. Tested across two players, a Skill, Block and worker exchange. |
| Guardian Mode Shift (`BGMode Shift`) | Official v2.30 pp. 13 and 15 enemy Block reset and Guardian example; imported Attack 2 text | A scoped Power preserves leftover Block long enough to test the live condition, then clears it after the action. This gives the printed mode decision precedence over the ordinary reset. Python changes the selected move when damage breaks the Block. |
| Guardian and A10 | Official v2.30 p. 15 Guardian example, imported two mode tracks and Python frozen definitions | Named replays compare the unbroken Attack cycle. A focused combat test covers the skipped Attack, reveal of Defensive A, Sharp Hide damage, Defensive B and return to Attack 1. |
| Shelled Parasite Vulnerable watcher (`BGVulnerableWatchPlayer`) | Python watcher on other attacking enemies; imported A7 bestiary calls out the Fungi Beast interaction but omits its timing; official v2.30 p. 24 gives ordinary Vulnerable timing | Implemented the Python marker as a one-action trigger that removes a token before the owner's attack. Whether the printed interaction removes the token before or after the other creature's attack remains unconfirmed. The test verifies the owner, live hit count, timing and expiry. |
| Shared other-attacker selection | Python typed other-attacking-enemies scope and official v2.30 p. 13 die intents | An effect selects other living enemies by their current hit declarations. Support bodies that grant Powers contribute zero hits. Tested with two attacking owners, an idle enemy, a dead enemy and worker exchange. |
| Shelled Parasite and A7 | Imported scripted actions, Python variants and the recorded Vulnerable watcher evidence | Named replays cover the scripted opening and loop. The A7 encounter test verifies the Fungi Beast's normal attack after the watcher resolves, including worker exchange at the pending reaction. |
| Shared same-row ally traits | Imported Centurion protection and Fury text; official v2.30 pp. 11 and 15 on rows | A typed trait selects living allies for row effects and distinguishes a defeated ally from an escaped one. The selector follows actor traits and assigned rows. Tests cover another row, an untagged actor and worker exchange. |
| Centurion variants and Mystic pairing | Imported Centurion Fury and Mystic-only protection text; Python frozen die maps | Named solo replays verify the attack and empty protection actions. The paired combat test verifies Block on the Mystic, an immediate switch away from the declared protection action on defeat, and the one-time Strength reaction after worker exchange. |
| Shared enemy die reroll | Imported Writhing Mass Reactive text specifies that all die actions change without triggering relics; official v2.30 pp. 12–13 describe the shared die | The typed reroll advances the combat RNG, updates all die-selected enemy intents, and keeps the original lock and scripted actions. A test covers six preview outcomes, two enemies changing together, no new relic window and worker exchange. |
| Shared Attack hit attribution | Imported Reactive refers to damage with an Attack; official v2.30 pp. 14 and 24 distinguish hits from direct damage | The active card or virtual Attack body supplies the category for each hit. A separate fact is emitted for actual HP lost to a hit in an Attack window. Tests cover blocked hits, physical Attacks, Skills using the same hit program, virtual Attacks and worker exchange. |
| Writhing Mass Reactive (`BGReactivePower`) | Imported Reactive text, Python nonlethal hit callback, official v2.30 pp. 14 and 24 attack and defeat timing | Each Attack hit that costs a surviving owner HP queues the shared enemy reroll. The focused test covers Block, the reroll preview and a lethal hit. The written reference leaves the frequency during multi-hit Attacks open, so the native callback follows Python's per-hit interpretation. |
| Writhing Mass | Imported die table and Python frozen definition; official v2.30 pp. 13–14 row targeting and shared die | Named replays verify the attacks, physical Daze, Vulnerable and Weak timing. Vulnerable doubles both hits on face 3 per the official multi-hit rule. The delayed die face uses the shared last-action ordering. |
| Shared targeted Attack retaliation | Imported Spiker text reacts after the Attack; Python captures one deferred amount per target; official v2.30 p. 13 gives immediate victory | A typed retaliation amount is captured once per target before its hit resolves. It queues at Attack completion even if the target died, provided combat continues. Tests cover repeat targeting, Block, last-enemy victory, and worker exchange during target selection. |
| Spiker Thorns (`BGSpiker`) | Imported Spiker text specifies one damage and a die action granting another Thorns; Python supplies the five-stack cap | A live typed damage amount scales with owner stacks and applies through the shared targeted Attack retaliation. Tests verify owner isolation and the cap. Printed confirmation of the cap remains pending. |
| Spiker (two die maps) | Imported Spiker action table and Python frozen variants | Named replays verify both die maps. A native combat test additionally verifies the starting Thorns, Attack retaliation and subsequent growth on a T face. |
| Shared Facing and separate enemy rows | Imported Shield and Spear text places Facing after start-of-turn effects; official v2.30 pp. 11–15 describe rows and turn windows; Python uses two choice cards | A typed row decision follows the complete start window and applies the living enemy's current Facing body in the chosen row. Public observations and worker exchange preserve the row and decision. Tests cover the distinction between row and start windows and reject duplicate marked rows. |
| Shield and Spear Different Rows (`BGDifferentRowsPower`) | Python placement marker and frozen encounter rows; official v2.30 pp. 11 and 15 row placement | Validates each marked enemy occupies a separate row. The focused setup test rejects placement in the same row. |
| Shield and Spear Surrounded (`BGSurroundedPower`) | Imported start-of-turn Facing text; Python implements the prompt through two internal choice cards | The Power enables the shared row decision before ordinary play. The timing test verifies that a start-of-turn reaction finishes before the options appear. |
| Shared outgoing damage limit | Imported Shield Facing text reduces damage the affected player deals to zero; official v2.30 p. 24 distinguishes damage from HP loss | Damage effects can identify their source. The resolver caps the source's damage after modifiers and before Block, including sourced card, relic, potion, orb and attachment damage. Tests cover two players, hits, a direct area effect, incoming damage, HP loss and worker exchange. |
| Shield Zero Damage (`BoardGame:BGZeroDamagePower`) | Imported Shield turn-three Facing and Python temporary modifier | Caps damage dealt by its owner at zero through the end-of-turn effects. A focused test verifies normal damage resumes after expiry. |
| Spire Shield and Spire Spear | Imported three-action tracks and Facing text; Python frozen lineup and Burning/Dazed supply destinations; official v2.30 pp. 11–15 and 24 | Named encounter replays cover both rows, switching rows, all scripted actions and each Facing penalty. A defeated opponent's former row remains a legal choice with no penalty under the printed permission to switch rows. The p. 18 FAQ confirms the empty-row choice. Tests cover defeating either enemy. |
| Enemy roster and Power registration | Frozen inventory and the Power definitions referenced recursively by the frozen Python enemies | Native registration matches all 141 monster keys. The frozen enemy definitions reference 31 distinct Powers, all registered. Individual tests exercise the Powers and rule corrections recorded above. |
| Printed encounter rewards | Official v2.30 pp. 8 and 13 reward visibility, choice and skip; frozen Python reward records and Boss Ascension adjustment | Prepared encounters carry rewards into combat and hand them to the run once on victory. Gold may be claimed after viewing an item, and an unrevealed item may be skipped without drawing it. Tested with Lagavulin, escaped Looter and worker exchange. The A10 one-Gold reduction follows Python pending printed-card verification. General Act, key, and Boss reward-deck scheduling still belongs to the wider run port. |
| Lagavulin sleeping and stunned intent | Official v2.30 p. 13 illustrates the opening sleep action, and the imported bestiary lists its fixed position. Python distinguishes waking on first HP loss. | The shared move represents sleeping until a typed condition interrupts it, then exposes the same idle action as stunned. Tests cover a fully blocked Attack, actual HP loss, preview, worker exchange and the next attack turn. |

## Solo run and Events

The run uses the [base-game reprint rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
and its printed FAQ. The Python run modules and imported English Event records
provide catalog and branch evidence where the rulebook does not reproduce the
individual card. This is the inventoried solo scope.

| Subsystem or Events | Source and port behavior |
| --- | --- |
| Map and encounter decks | Rulebook pp. 4, 9–10 and 20, plus Python `run_map.py` and `encounter_deck.py` for named encounter composition. The scheduler accepts supplied Acts I–III map layouts as Python does. Only the active map is observed. Face-down tokens have no kind or burning marker until entered. The [designer's Boss visibility ruling](https://boardgamegeek.com/thread/3442775/boss-hidden) allows inspection of the Boss already assigned to the board. The remaining Boss deck, future Acts and the second Ascension 13 Boss stay private until assigned. |
| Campfire | Rulebook pp. 9 and 22. Rest heals 3 HP and uses the existing Rest hooks. Smith upgrades one physical copy. Recall spends the room action for Ruby. |
| Ascension and region change | Rulebook pp. 4, 20 and 22, Python `ascension_start.py` and `ascension_boss.py`. Normal card rewards reshuffle on Acts II and III. Act III requires a distinct second boss at Ascension 13. |
| Physical reward decks | Rulebook pp. 4, 8 and 20 for separate supplies, ticket substitutions and cycling unclaimed copies. Python normal, rare, curse and colorless modules supply identities and multiplicities. |
| Combat and treasure rewards | Rulebook pp. 8–9 and 13, plus encounter reward catalog. Multiple reveals may remain visible before committing a choice. If an explicitly supplied deck contains a duplicate of an owned relic, the revealed copy can still be returned to its source deck. The claim is unavailable while that relic is owned. |
| Keys and Act IV | Rulebook pp. 20 and 22. Sapphire replaces an elite or treasure relic, correcting the Python Merchant option. A revealed skipped relic returns to the bottom under the general discard rule. The Burning Elite replaces a dark-back Encounter token and supplies both Burns before the opening hand. The regular Encounter token is used again in later Acts after the Emerald Key is gained. The user confirmed that the standard Heart map goes directly from the Merchant to the Heart. The Shield and Spear Elite is inserted at Ascension 11, as specified by p. 20. |
| Merchant | Rulebook pp. 8–9 and 20 and existing item price definitions. The imported Old Coin text calls for a discard and redraw. Elixir follows p. 8 by returning the copy to the bottom, where Python removes it from the supply. Copies unavailable because the relic is owned or already stocked also cycle to the bottom. |
| Purification Shrine | The Purifier face printed on p. 9 offers Pray (remove one card) and Cleanse (remove all Curses). Elixir omits the additional Leave branch from Python. The replay fixture records the printed menu and checks the Cleanse transition against Python. Bottled and nonpurgeable copies remain protected. |
| Augmenter, Back to Basics, Beggar, Bonfire Elementals, The Cleric, Designer, Falling, Golden Wing, Living Wall, Transmogrifier | Python Event definitions and imported Event records. Shared staged choices, HP costs, physical card restrictions and deck operations. Individual printed card checks are pending. |
| Upgrade Shrine | The [photographed card](https://www.meeplemountain.com/reviews/slay-the-spire-the-board-game/) corroborates the Python rewards. Pray upgrades one chosen card. Sacrifice loses 2 HP and upgrades two random cards. |
| Big Fish | The [photographed card](https://www.meeplemountain.com/reviews/slay-the-spire-the-board-game/) and imported text corroborate the four options, including the relic followed by a Curse. Rulebook pp. 7–8 allow skipping the relic. The Curse is gained after equipment effects resolve, so acquired Omamori prevents it. Python exposes the Curse and requires a relic claim first. |
| Golden Idol and World of Goop | Imported text and frozen Python establish the relic options and their ordered penalties. Rulebook pp. 7–8 permit declining the relic. Golden Idol still deals its recorded damage and World of Goop still grants its Curse. Fresh individual printed checks are pending. |
| Cursed Tome, Face Trader, Forgotten Altar, Golden Shrine, N'loth, Note for Yourself, Secret Portal, The Moai Head, Tomb of Lord Red Mask, We Meet Again, Winding Halls, Woman in Blue | Python and imported Event options. Face Trader acquires before choosing a payment. Note for Yourself removes the chosen card from its source deck, including a foreign rare drawn via Golden Ticket. The imported Altar and Moai options explicitly say to lose HP. Fresh individual printed checks are pending. |
| Knowing Skull and Sensory Stone | The [Japanese card transcriptions](https://sakon6172.com/slay-the-spire-the-boardgame-event-list/) support the menus retained from Python. Knowing Skull allows one or two choices from potion, gold, and normal card reward. Elixir follows the imported and Japanese text by applying the reward before 1 HP loss for each choice. Sensory Stone offers one or two colorless rewards, with 2 HP loss after the second option's rewards. |
| The Library | Imported Read text and rulebook p. 8 support a five-card physical offer with an optional claim. The [Japanese card transcription](https://sakon6172.com/slay-the-spire-the-boardgame-event-list/) corroborates the five-card reward and describes Sleep as healing 3 HP. Elixir tests the same result with Night Terrors, Coffee Dripper, Regal Pillow, and Peace Pipe in play. |
| Hallway Encounter and Merchant Encounter | The [Japanese card transcriptions](https://sakon6172.com/slay-the-spire-the-boardgame-event-list/) describe treating the space as an encounter or Merchant and replacing the card when drawn in the first Act I Event space. The replacement uses visited Event spaces rather than Python's floor-two check. Hallway Encounter uses ordinary encounter rewards under rulebook pp. 9 and 13. Fresh English printed checks are pending. |
| Colosseum | The imported English and [Japanese transcriptions](https://sakon6172.com/slay-the-spire-the-boardgame-event-list/) describe fighting a standard encounter or an Elite. Rulebook p. 13 grants the selected enemy card's printed rewards. Elixir keeps those rewards, including a potion when printed, rather than the frozen Python override of zero Gold and an Elite-only relic. The tests distinguish Warm Up encounters with and without a printed potion. |
| Mind Bloom | Python and imported Event records. Elixir upgrades two cards before losing 3 HP for Awake, matching the [Japanese card transcription](https://sakon6172.com/slay-the-spire-the-boardgame-event-list/). An end-to-end War test covers the relic reward and the separately scheduled Act Boss. The Japanese transcription also lists a normal card reward for its combat branch. That differs from the imported English War wording and needs a comparison with the English card face. |
| Gremlin Wheel | The Curse prize on the [photographed card](https://gomagcdn.ro/domains2/lexshop.ro/files/product/large/slay-the-spire-the-board-game-868862.webp) and in the imported text grants one Curse. Rulebook p. 7 takes that card from the top of the deck. The frozen Python fixture records the second-card behavior and the Elixir replay asserts the rule-based result. |
| Accursed Blacksmith, Dead Adventurer, Laboratory, Scrap Ooze, The Joust, The Mausoleum | Imported options and Python's die-result branches, with rulebook p. 19 for timing. The shared die controls replace embedded relic-specific menu branches. Dead Adventurer retains the frozen floor-two replacement and its initial Leave choice pending confirmation of its printed wording. Tests cover the lock boundary and resolve every registered Event through a room transition. Individual printed checks and full branch-by-branch Python replay parity remain pending. |
| Neow | Rulebook pp. 3–4 and 20, physical retail Neow deck photo (all 20 faces), and Python `neow.py` / `run.py`. Solo setup grants the Loaded Die and 2 Gold. All 20 physical cards share the red opener `Gain [3 Gold] [Card Reward]` (solo starts with 2 + 3 = 5 Gold total), match all 20 blue-option triplets, and carry the unlock padlock on exactly the 6 colorless-option cards (14/20 split). Reveal the three blue options before resolving the red reward, then choose one blue option (`min_gold: 3` for Gold-cost options). **Open fix:** `Run.start_opening/2` currently omits the `+3 Gold` from the red opener; `Neow.definition/1` also runs HP/Gold costs before rewards whereas printed Option 3 lists reward before cost (Curse already follows the reward so Omamori applies). |

Quick Start, Daily Climb, and Custom Runs are outside the Elixir simulator scope.

A native master-deck removal runs the removed definition's effect, including the
Parasite HP loss. Owned relics from a physical supply retain their source for
discarding and may use their manually activated abilities where the current
Event permits it. Under rulebook p. 8, a discarded relic goes to the bottom of
its source deck. Equip and manual effects finish before the relic returns.
This includes the separate Calling Bell reward decisions and their final Curse
gain. The frozen Python inventory removes spent copies from their supplies.

Encounter and Elite cards return to their supply after a win under rulebook
p. 13. The first-encounter supply is separate and its drawn card is set aside
under pp. 4 and 9. Combat cleanup clears Block and the other combat resources
on the player board before the next room (p. 13). The run represents Energy as
zero between fights and initializes it when combat starts. Later Elite card
offers carry the inventoried upgraded-card
flag through selection. The selected copy is upgraded while the unselected
physical copies return unchanged.

`scripts.port_run_fixtures` generates a shared fixture for 33 deterministic
Event cases. It tracks legal options, persistent resources, physical deck
changes, and ten coupled die outcomes. Elixir resumes each decision from its
version-1 worker checkpoint and compares public card mechanics independently
from the private replay state. Moai Head and Forgotten Altar retain the Python
damage output in the fixture and assert direct HP loss in Elixir, based on the
imported option wording and the rulebook distinction between damage and HP
loss. Their printed faces remain unchecked.
Event observations describe encounter kind, required die faces, and deck or
inventory thresholds without including the encounter that will be drawn.
`Run.preview/2` computes public consequences for supported immediate
transitions, including visible Merchant card and potion purchases and removal
of cards without a removal effect, plus visible combat rewards for cards,
upgrades, and potions. It stops before hidden rooms, reward reveals, encounter
setup, and Act setup.
Relic acquisition and transforms can reveal hidden information and resolve
through gameplay.

The solo combat handoff installs the selected character's starting ability and
provides the printed 10 Dazes and 36 Status cards (rulebook pp. 3–4, 6 and 24).
Burning Elite draws its two starting Burns from those 36. The shared Status
supply assigns a face when a copy is gained. The imported Void variant uses
the same physical supply convention pending a separate printed-face check.

End-of-combat potion abilities transfer their revealed potions to the ordinary
reward window, where printed rewards can be inspected before the player decides
what to take (rulebook p. 8). Lethal Terminal damage at combat end ends the
run before keys, rewards, boss credit, or Insanity can resolve (pp. 2 and 21).
A native Ascension 13 progression test reaches
the Heart from Act I, collects all three keys, completes two different Act III
boss fights, and resolves the Act IV Merchant and Elite.

### Open run rules

- Woman in Blue's imported option list includes a third purchase and two exit
  labels. Printed wording or an official ruling is needed to establish the
  available choices and their costs. The Japanese Knowing Skull and Sensory
  Stone transcriptions corroborate their frozen menus. The imported boss
  information and third quantity remain unconfirmed for the English faces.
- The imported Wing Statue (Golden Wing), Scrap Ooze and World of Goop text
  specifies HP loss. Elixir follows that wording and applies the rulebook
  distinction between damage and HP loss (pp. 18 and 24). Wing Statue removes
  the card before the HP loss and World of Goop grants gold before the HP loss,
  in the order listed in the imported options. Replay fixtures retain the
  Python damage output and assert the corresponding HP loss expectations.
  The Japanese transcriptions corroborate the amounts. The English faces
  remain unchecked. Golden Idol follows its recorded damage rule. The Japanese
  Ancient Temple transcription instead lists direct HP loss, so the edition
  wording needs comparison.
- All 20 physical Neow faces, the 6 colorless-unlock padlocks (14/20 split),
  and the shared red opener (`Gain [3 Gold] [Card Reward]`) are now verified
  against retail cards; `Run.start_opening/2` still needs the `+3 Gold` red
  opener fix (plus optional reward-before-cost alignment in `Neow.definition/1`).
- The Colosseum has no confirmed source for an incidental potion beyond the
  enemy card's printed rewards. The Library's imported localization includes
  a separate Peace Pipe UI fragment in addition to the
  base Sleep option. Printed wording or an official ruling is still needed to
  establish whether any Rest relics interact with Sleep.
- Event membership uses the frozen act registrations and official deck counts.
  The inferred single Ascension Hallway in Act III still needs card evidence.
  Native worker replays and the Python replay cases do not establish individual
  printed parity.

The first Exordium Event room is the redraw condition for Hallway Encounter,
Merchant Encounter, and Dead Adventurer, even on a later floor. Dead
Adventurer’s imported localization explicitly refers to the first Event room.
The Japanese card transcription uses the same wording for the other two.
The frozen Python version checks floor two.
[Japanese event card transcription](https://sakon6172.com/slay-the-spire-the-boardgame-event-list/).

Dead Adventurer’s follow-on fight shares the same room, so die-control relics
committed during Search stay spent for the fight under rulebook p. 19.

The imported Mind Bloom option lists two upgrades before losing 3 HP. Elixir
uses this order even at lethal HP. The published Japanese card transcription
uses the same order. The English wording comes from the imported localization.

Rulebook p. 22 places the Sapphire Key on Elite and Treasure relic rewards.

The three discarded-event and Old Coin marker definitions remain available for
historical codec and catalog lookups. They are absent from playable supplies.

Verify from `elixir` using `mix test` and `mix format --check-formatted`.
