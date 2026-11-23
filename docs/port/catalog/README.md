# Elixir catalog evidence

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
limits, and cleanup. This checks shared rules; fresh printed-card numerical
verification remains pending wherever indicated below.

| Entity | Base evidence | Upgrade evidence | Detail |
| --- | --- | --- | --- |
| Dark Shackles | Python zero-cost Skill and imported Block per enemy intending to attack; official v2.30 Block cap; fresh printed values pending | Three Block per attacker instead of two | 384 source plays cover multiple/zero-damage hits, defeated enemies, Dexterity, cap, Exhaust and previews; each attacker grants Block separately and queues its own Juggernaut reaction; see [intent queries](../enemy_intent_queries.md) |
| Establishment Power | Python retained-card reduction/deferred stacks and imported next-start timing; official v2.30 p.12 ability window; fresh printed check pending | Runtime stacked reduction | Typed per-copy grants at start of turn replace Python passive/deferred storage; 360 actual-Power cost/payment cases, next-turn timing and expiry; see [card discounts](../card_discounts.md) |
| Establishment | Python one-Energy Power granting one stack; imported start-of-turn text; fresh printed values pending | Two stacks, same cost | Both variants, combined physical sources, no immediate discount, retained Protect payment, newly drawn exclusion and renewal across rounds |
| Retain Card Power (Well-Laid Plans) | Python inline `RetainCard` capacity and imported end-turn text; official v2.30 p.12 ability window; fresh printed check pending | Runtime stacked capacity | Shared source picker fixtures, innate/forced exclusions, Ethereal grants, optional subsets and retention memory; see [card-choice conditions](../card_choice_conditions.md) |
| Well-Laid Plans | Python one-Energy cost and one-stack grant; imported text; fresh printed values pending | Two stacks, same cost | Physical Powers combine capacity; repeated rounds require renewed choices; earlier retention memory does not exclude a copy; actual Ethereal grant and decline lifecycle |
| Ragnarok | Python five individually selected one-damage hits and imported target text; official v2.30 pp.14/24 grouped status rules; fresh printed values pending | Six hits, same three-Energy cost | 192 actual source paths compare every hit, target switches and deaths; shared snapshots, deferred Envenom, once-per-target Vulnerable, physical cleanup and Combat exchange; see [selected hits](../selected_hits.md) |
| Carve Reality | Python legal optional target pairs and imported one-or-two-enemy text; official v2.30 pp.12/14/24 selection and grouped modifiers; fresh printed values pending | Four damage per selected enemy instead of three | 72 source scenarios cover every primary/other target pair, death, Block, independent Vulnerable, one Weak cleanup, deferred Envenom and full combat optional actions; see [enemy choices](../enemy_choices.md) |
| Choke | Python target Weak/Poison scaling and imported text; official v2.30 pp.14/24 hit rules; fresh printed values pending | Four base damage instead of three | 576 actual resource scenarios, eligible-token preservation, hit modifiers and payment; see [resource-scaled cards](../resource_scaled_cards.md) |
| Reach Heaven | Python Miracle scaling and imported held-token text; official p.12 pay-before-resolve correction; fresh printed values pending | Two extra damage per remaining Miracle | 192 actual scenarios retain raw Python pre-payment snapshot damage beside equivalent explicit-Miracle-use results |
| Talk to the Hand | Python hit then repeated Miracle-count Block and imported text; official cap/sequencing applied; fresh printed values pending | Three base damage instead of two | 768 actual scenarios, post-payment tokens, separate Block facts, Dexterity, deferred Juggernaut and immediate victory |
| Dramatic Entrance | Recorded printed chosen-row correction, Python values and imported first-turn text; official row/Boss and round sequencing; fresh printed values pending | First-round bonus three instead of one | 288 row fixtures across rounds 1/2/4; full combat first-to-second-round behavior and physical Exhaust |
| Wreath of Flame | Python chosen-X gain/payment; imported lose-X text corrects actual-gain expiry at cap; official Strength cap/end-turn window; fresh printed check pending | Discards instead of Exhausting | 72 scenario groups enumerate all legal X payments; raw source expiry retained beside literal-X correction; see [resource-scaled cards](../resource_scaled_cards.md) |
| Conjure Blade Power | Python starter-Strike tag bonus and imported scope; official v2.30 pp.14/24 hit modifiers; fresh printed values pending | Runtime stacked state | Shared actual-Power fixtures verify eligible hits, non-starter exclusion, Block/modifiers and absence of a Defend bonus |
| Conjure Blade card | Python chosen-X payment and X+1 stack grant; imported text; fresh printed check pending | X+2 grant | Every legal payment at zero through six Energy, independent physical Powers and additive Apotheosis interaction; see [scoped bonuses](../scoped_card_bonuses.md) |
| Apotheosis Power | Python tag-filtered stack effects and imported starter scope; official v2.30 pp.14/24 modifiers/cap; fresh printed values pending | Runtime stacked state | Starter upgrades across three non-Defect characters, non-starter exclusion, Dexterity, repeated hits and grants; see [scoped bonuses](../scoped_card_bonuses.md) |
| Apotheosis card | Python two-Energy cost, one-stack grant and persistent Power cleanup; imported text; fresh printed check pending | One Energy; same persistent grant | Python's redundant Exhaust flag does not override its Power cleanup; imported text has no Exhaust instruction; physical copies stack and remain in Powers |
| Escape Plan | Python actual draw-result continuation and imported Skill check; official v2.30 p.12 sequencing; fresh printed check pending | Unconditional Block before draw, matching Python/imported text | 480 shared-generator cases, all card kinds, draw prohibition, reshuffles, Dexterity/cap, mandatory callbacks and deferred abilities; see [draw results](../draw_results.md) |
| Judgment | Python seven-HP threshold/Ethereal and imported set-HP-to-zero text; official v2.30 pp.12/13 cleanup; fresh printed values pending | Eight-HP threshold, Retain replaces Ethereal | Actual card plays across thresholds and enemy Block; non-damage defeat, Poison release, hand lifecycle and immediate victory; see [defeated tokens](../defeated_tokens.md) |
| The Bomb Powers (10/12) | Python non-Attack damage to ALL enemies; imported all-enemy text; official v2.30 p.12 end-turn timing; fresh printed values pending | Twelve damage instead of ten | Expiry-only callback, all rows and Boss, Block absorption, no Strength/Weak/Vulnerable hit modifiers |
| The Bomb card | Python two-Energy cost and three end-turn countdown; imported text; fresh printed check pending | Distinct twelve-damage Power; same duration | Independent physical countdowns, lethal expiry cleanup and immediate victory before Burn or other end-turn abilities; see [timed Powers](../timed_powers.md) |
| Devotion Power | Python ordered Miracle/draw callback and imported text; official v2.30 p.12 post-draw timing; fresh printed check pending | Runtime independent durations | Miracle cap, no surplus Energy per qualified Power convention, hidden draw boundary and final callback before source Exhaust |
| Devotion card | Python one-Energy cost and three callbacks; imported expiry text; fresh printed check pending | Four callbacks instead of three | Shared timed-card fixtures, independent source copies and final Exhaust abilities; see [timed Powers](../timed_powers.md) |
| Wraith Form Power | Python timed renewal callback; imported round protection; official v2.30 p.12 post-draw ability timing; fresh printed check pending | Runtime independent durations | Shared timed countdown renews one-HP budget except final tick; expiry Exhausts the physical source |
| Wraith Form card | Python cost/rounds and imported text; prior-loss cap correction carried from known gaps; fresh printed check pending | Three rounds instead of two | Immediate protection, independent physical copies, no budget refresh on reapplication; see [timed Powers](../timed_powers.md) and [HP-loss budgets](../hp_loss_budgets.md) |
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
| Distraction Power | Python callback parity; recorded printed token-addition interpretation; fresh printed check pending | Fixed two Block; stacked-copy interpretation pending | Enemy recipients and once-per-turn actual additions |
| Distraction card | Python cost and Power grant; printed card pending | Cost one instead of two | Physical persistence, deferred Block and next-turn reset |
| Heavy Blade | Printed rulebook p.7 inspected | Python verified; printed image pending | Behavior, tests and limits |
| Sentinel | Python reference parity; printed check pending | Python reference parity; printed check pending | Solo behavior and multiplayer limit |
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
| Vigilance | Python solo Block/Calm; teammate targeting and printed check pending | Same evidence limits | Block before stance entry and later Wrath/enemy absorption |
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
| Wallop | Python HP-loss-derived Block; printed/overkill checks pending | Larger hit; same evidence limits | Shared HP difference, shields, caps, healing and victory correction; Footwork icon bonus intentionally corrects Python ([notes](../block.md)) |
| Flurry of Blows | Python stance-history hit count; printed check pending | Three-hit conditional group; same evidence limits | Captured count, deferred stance changes and full-turn reset |
| Ironclad Strike (`BGStrike_R`) | Python `strike_red` and imported Hit text; fresh printed check pending | Two damage; same evidence limits | Cost one, starter/Strike metadata, shared hit modifiers and 96 replay cases |
| Ironclad Defend (`BGDefend_R`) | Python `defend_red` and imported Block text; fresh printed check pending | Two Block to any player per imported text; solo recipient only | Cost one, starter metadata, Block cap and 16 replay cases; multiplayer recipient remains unsupported |
| Silent Strike (`BGStrike_G`) | Python `strike_green` and imported Hit text; fresh printed check pending | Two damage; same evidence limits | Cost one, starter/Strike metadata, shared hit modifiers and 96 replay cases |
| Silent Defend (`BGDefend_G`) | Python `defend_green` and imported Block text; fresh printed check pending | Two Block to any player per imported text; solo recipient only | Cost one, starter metadata, Block cap and 16 replay cases; multiplayer recipient remains unsupported |
| Watcher Strike (`BGStrike_W`) | Python `strike_watcher` and imported Hit text; fresh printed check pending | Two damage; same evidence limits | Cost one, starter/Strike metadata, shared hit modifiers and 96 replay cases |
| Watcher Defend (`BGDefend_W`) | Python `defend_watcher` and imported Block text; fresh printed check pending | Two Block to any player per imported text; solo recipient only | Cost one, starter metadata, Block cap and 16 replay cases; multiplayer recipient remains unsupported |
| Neutralize | Python `neutralize` and imported Hit/Weak text; fresh printed check pending | Two damage then one Weak; same evidence limits | Zero-cost ordered hit/Weak, caps, 288 replay cases and immediate-victory correction |
| Ghostly Armor | Python `ghostly_armor` and imported text; fresh printed check pending | Same evidence limits | Solo Block and cap; any-player targeting remains unsupported |
| Protect | Python `protect` and imported text; fresh printed check pending | Same evidence limits | Solo Block and cap; any-player targeting remains unsupported |
| Good Instincts | Python `good_instincts` and imported text; fresh printed check pending | Same evidence limits | Solo Block and cap; any-player targeting remains unsupported |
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
| Clumsy | Python only; imported localization absent; printed check pending | No upgrade | Unplayable, end-turn Ethereal Exhaust; shared held-card cleanup fixtures; nested Feel No Pain/Decay ordering unresolved ([notes](../reactions.md)) |
| Regret | Python `regret` and imported text; fresh printed check pending | No upgrade | Unplayable, mandatory per-copy Retain; shared held-card cleanup fixtures |
| Decay | Python `decay` and imported text; fresh printed check pending | No upgrade | End-turn one damage, Block absorption without hit modifiers; shared held-card cleanup fixtures; nested Exhaust ability ordering unresolved ([notes](../reactions.md)) |
| Doubt | Python `doubt` and imported text; fresh printed check pending | No upgrade | End-turn one Weak, token cap three; shared held-card cleanup fixtures |
| Shame | Python `shame` and imported text; fresh printed check pending | No upgrade | End-turn loss of one Block, bounded at zero; shared held-card cleanup fixtures |
| Pain | Python `pain` and imported text; fresh printed check pending | No upgrade | End-turn one direct HP loss only with two or fewer held cards; shared held-card cleanup fixtures |
| Backstab | Python `backstab` and imported text; fresh printed check pending | Same evidence limits | Live target-full-HP bonus before ordinary hit modifiers; Exhaust |
| Perfected Strike | Python `perfected_strike` and imported text; fresh printed check pending | Same evidence limits | Filtered Strike hand count excludes playing physical copy; live per-Strike scaling |
| Foreign Influence | Python `foreign_influence` and imported text; fresh printed check pending | Same evidence limits | Solo damage branch only; printed other-player Attack-copy option remains unsupported per known gaps |
| Predator | Python `predator` and imported text; fresh printed check pending | Same evidence limits | Hit then draw two immediately; final-enemy victory interrupts draw; imported any-player draw recipient remains solo-only |
| Dodge And Roll | Python `dodge_and_roll` and imported text; fresh printed check pending | Same evidence limits | Two/three separate capped Block grants; any-player recipients remain solo-only |
| Prostrate | Python `prostrate` and imported text; fresh printed check pending | Same evidence limits | Block one/two before one token; separate capped resources; [surplus provenance limit](../miracles.md) |
| Pray | Python `pray` and imported text; fresh printed check pending | Same evidence limits | Token gain then two draws and no-draw lock; deferred Exhaust draws respect lock; [surplus provenance limit](../miracles.md) |
| Collect | Python `collect` and imported text; fresh printed check pending | Same evidence limits | Two/three tokens; cost one and Exhaust; [surplus provenance limit](../miracles.md) |
| Deus Ex Machina | Python `deus_ex_machina` and imported text; fresh printed check pending | Same evidence limits | Two/three tokens; cost zero and Exhaust; [surplus provenance limit](../miracles.md) |
| Worship | Python `worship` and imported text; fresh printed check pending | Same evidence limits | Chosen X payment then X+1 tokens; upgrade adds Retain; Exhaust; [surplus provenance limit](../miracles.md) |
| Brilliance | Python `brilliance` and imported text; fresh printed check pending | Same evidence limits | Two/three damage per post-payment stored token; grouped zero-hit cleanup and modifiers; [surplus provenance limit](../miracles.md) |
| Study Power | Python `powers.study` and imported Calm/draw text; fresh printed check pending | Fixed two draws regardless of combined stacks | Owner-scoped post-draw start window; Calm checked at trigger time; draw prevention and hidden preview boundary |
| Study card | Python `cards.study` cost two and two-stack grant; imported text; printed check pending | Cost one; same evidence limits | Persistent physical copies combine stacks but retain fixed-two ability; full-turn normal draw then Study |
| Berserk Power | Repository-recorded printed row correction; Python callback/imported text; fresh printed check pending | Stacks scale damage per Exhaust | Fresh chosen row including Boss, ordinary damage independent of hit modifiers, captured stacks and deferred resolution |
| Berserk card | Python cost one and one-stack grant; printed check pending | Two-stack grant; same evidence limits | Persistent physical Powers; Fiend Fire finishes before per-copy Exhaust reactions |
| A Thousand Cuts Power | Repository-recorded printed row correction; Python callback/imported text; fresh printed check pending | Runtime stacks scale ordinary damage | One fresh row/Boss choice per reshuffle, deferred until printed draw finishes; hit modifiers do not apply |
| A Thousand Cuts card | Python cost two and five-stack grant; printed check pending | Seven-stack grant; same evidence limits | Stacked physical copies, draw/reshuffle trigger and Battle Trance draw lock before reaction |
| Juggernaut Power | Python callback/imported text; official Block cap and actual-gain correction ([notes](../block.md)); fresh printed check pending | Runtime stacks scale damage | One fresh enemy choice per positive gain event, including gains reaching 20; zero actual gains do not trigger |
| Juggernaut card | Python cost two/one-stack grant; printed check pending | Two-stack grant; same evidence limits | Physical copies, separate Dodge and Roll grants, captured trigger amounts and modifier-independent damage |
| Sadistic Nature Power | Python `powers.sadistic` callbacks/imported text; fresh printed check pending | Runtime stacks scale damage per token | Actual new-token count and captured recipient; capped attempts/player debuffs excluded; Python groups one application event into one scaled damage effect (independent printed grouping check pending) |
| Sadistic Nature card | Python cost one/one-stack grant; printed check pending | Two-stack grant; same evidence limits | Combined physical Powers, Shockwave row recipients, shared Poison scarcity and deferred liveness |
| Madness / Free Card Power | Python `powers.free_card`, imported Madness card and Power text; fresh printed check pending | One-use capped state; no upgraded Power | Any typed card cost waived, including explicit X=0; consume at start and expire after end-turn abilities; overlapping/autoplay convention remains qualified ([notes](../card_play_rules.md)) |
| Madness card | Python cost zero/one-use grant, imported card text; fresh printed check pending | Adds Retain; same evidence limits | Exhaust, zero Energy Attack/Skill/Power/X plays and unspent next-turn expiry |
| Swivel / Free Attack Power | Python `powers.free_attack`, imported Swivel card and Power text; fresh printed check pending | One-use capped state; no upgraded Power | Only Attack costs waived, explicit X=0, zero-cost use consumes it, end-turn expiry; overlapping/autoplay convention qualified ([notes](../card_play_rules.md)) |
| Swivel card | Python cost two/Block two then grant; imported text; fresh printed check pending | Block three; imported any-player recipient remains solo-only | Separate Block and Power application, intervening Skill preserves waiver and Madness overlap |
| Corruption Power | Python `powers.corruption`; imported card/Power localization absent; printed check pending | One-stack persistent state | Filtered Skill cost waiver and captured Exhaust cleanup, including autoplay and suspended choices ([notes](../card_play_rules.md)) |
| Corruption card | Python `cards.corruption` cost three and one-stack grant; localization absent; printed check pending | Cost two; same evidence limits | Physical Power persistence, True Grit with Dark Embrace/Feel No Pain, retained Skills across turns and X=0 |
| Bullet Time | Python `cards.bullet_time` and known returned-copy gameplay gap; imported localization absent; printed check pending | Cost two instead of three; same evidence limits | Draw lock before current-hand free grants; later draws/recovery excluded; retained grants expire at turn end; leaving-and-returning copies lose the grant by Python convention, official interpretation unresolved ([notes](../card_cost_grants.md)) |
| Thinking Ahead | Python values and imported draw-then-topdeck text; corrects pre-draw hand guard ([notes](../card_movement.md)); fresh printed check pending | Draw three instead of two; same evidence limits | Every post-draw choice, initially empty hands, draw locks, Exhaust and deferred Dark Embrace draws |
| Iron Wave Spear option | Python hit two/Block one and imported hit/Block text; fresh printed check pending | No upgrade | Unplayable Status definition used as a printed branch; hit modifiers apply without a separate option card play |
| Iron Wave Shield option | Python hit one/Block two and imported hit/Block text; fresh printed check pending | No upgrade | Unplayable Status definition used as a printed branch; final-enemy hit stops later Block |
| Iron Wave | Python cost one, hit one/Block one; imported text; printed check pending | Ordered Spear/Shield alternatives; same evidence limits | Original enemy target preserved, one Attack play, parent Weak/Vulnerable lifetime correction, deferred cleanup and immediate-victory correction ([timing](../printed_options.md)) |
| Become Almighty option | Python one Strength and imported icon count; fresh printed check pending | Two Strength; same evidence limits | Unplayable Status alternative; selected Wish branch gains capped Strength without a second play |
| Live Forever option | Python ten Block and imported Block placeholder; fresh printed check pending | Fifteen Block; same evidence limits | Unplayable Status alternative; official cap correction and actual Block-gain reactions |
| Fame and Fortune option | Python four Miracles and imported icon count; fresh printed check pending | Five Miracles; same evidence limits | Unplayable Status alternative; manual versus free surplus convention remains qualified ([notes](../miracles.md)) |
| Wish | Python cost three/options and imported choose-one text; fresh printed check pending | Selects all upgraded alternatives; same evidence limits | One parent Skill and Exhaust; original payment before choice, selected resource before deferred abilities ([timing](../printed_options.md)) |
| Anger | Python hit one/cost zero and imported topdeck text; fresh printed check pending | Hit two; same evidence limits | Shared hit modifiers then parent topdeck cleanup, exact known redraw and final-enemy boundary |
| Setup | Python Energy one and imported any-player text; fresh printed check pending | Energy two; same evidence limits | Cost zero, Energy cap six and Exhaust; teammate recipient remains unsupported |
| Panacea | Python and imported clear-Weak/Vulnerable text; fresh printed check pending | Any player becomes all players; solo only | Cost zero, Retain, Exhaust and ordered live token removal; multiplayer recipients remain unsupported |
| Piercing Wail | Python Block one then row Weak one and imported text; fresh printed check pending | Block three; same evidence limits | Block cap before choice, one row/Boss and Exhaust, deferred resource reactions |
| Vault | Python and imported non-Retain discard/draw five/gain three Energy; fresh printed check pending | Cost two instead of three; same evidence limits | Filtered simultaneous manual discard, no hand limit, shuffle parity, draw lock and deferred discard abilities |
| Dexterity Power | Python persistent stack tracking and imported Footwork per-icon bonus; fresh printed check pending | Stacks are runtime state | Shared typed card Block quantities, cap 999, removal and owner scope; Wallop correction ([notes](../block.md)) |
| Footwork | Python cost two/one persistent Dexterity and imported per-icon text; fresh printed check pending | Adds Retain; same cost and grant | Physical Power copies stack, persist across turns, modify later Attacks/Skills and respect Block cap ([notes](../block.md)) |
| Burn | Python unplayable end-turn one damage and imported text; fresh printed check pending | No upgraded definition in frozen inventory | Block absorption, fixed non-hit damage, lethal cleanup boundary and Exhaust-to-supply ([rules](../exhaust_destinations.md)) |
| Dazed | Python/imported unplayable Ethereal; official p.24 supply destination checked | No upgrade | End-turn Exhaust and callbacks, returned copy excluded from recovery/counts |
| Slimed (`BGSlimed`) | Python legacy/manual-only Status, cost one and Exhaust; no separate matching imported key found | No upgrade | Return to supply; distinct from mandatory-payment Void/Slimed reference variant; fresh printed variant mapping unresolved |
| Void/Slimed (`BGVoidCard`) | Python and imported immediate one-Energy payment/Exhaust on draw; fresh printed check pending | No upgrade | Mandatory callback before next draw; insufficient Energy leaves a playable cost-one Status; return to supply ([timing](../draw_callbacks.md)) |
| Duality Block option | Python fixed two Block, explicitly excludes Dexterity; imported Yin text; printed check pending | No upgrade | Unplayable Status body only; Block cap and no card bonus; Relic lifecycle outside scope |
| Duality damage option | Python fixed two non-hit damage and chosen enemy; imported Yang text; printed check pending | No upgrade | Unplayable Status body only; Strength/Weak/Vulnerable independence and target choice; Relic lifecycle outside scope |
| Gremlin Horn draw option | Python draw one and imported Versatility text; printed check pending | No upgrade | Unplayable Status body only, exact known draw; Relic lifecycle outside scope |
| Gremlin Horn Energy option | Python gain one Energy and imported Throughput text; printed check pending | No upgrade | Unplayable Status body only, capped Energy; Relic lifecycle outside scope |
| Combust Power | Python active body and recorded printed chosen-row correction; imported once-per-turn text; fresh printed check pending | Runtime stacks scale fixed non-hit damage | Row/Boss targets, shared manual/fallback allowance and no HP loss; unused automatic fallback remains qualified ([notes](../active_powers.md)) |
| Combust card | Python cost one/one-stack grant and imported text; fresh printed check pending | Two-stack grant, same cost | Physical persistent copies, fresh-turn reset and reapplication without refreshing a spent use |
| Battle Hymn Power | Python active callback and imported once-per-turn/Wrath text; fresh printed check pending | Runtime stacks scale both base and Wrath bonus | Chosen-enemy non-hit damage, ordinary hit modifiers excluded; shared manual/fallback allowance ([qualification](../active_powers.md)) |
| Battle Hymn card | Python cost one/one-stack application and imported text; fresh printed check pending | Two stacks at the same cost | Combined physical Powers, live stance bonus and unchanged hit tokens |
| Barricade card | Python persistent flag/cost two and imported keep-leftover-Block text; fresh printed check pending | Cost one, same effect | Physical Power copies, capped live Block after damage, repeated turn resets and normal Energy reset ([notes](../reset_retention.md)) |
| Barricade retention policy | Elixir structural representation of Python `player_barricade`, not an extra inventoried Python Power | Boolean semantics via maximum one stack | Shared Power reset policy; additional physical copies do not multiply Block or create gain events |
| Omega Power | Python callback, repository-recorded printed chosen-row correction and imported end-turn text; fresh printed check pending | Runtime stacks scale fixed non-hit damage | Chosen row/Boss, shields, unchanged hit tokens, repeated turns and immediate victory before discard |
| Omega card | Python cost three/five-stack application and imported text; fresh printed check pending | Six-stack application at the same cost | Persistent physical copies combine, no manual activation, fresh end-turn choices |
| Panache Power | Python conditional row callback and imported empty-hand text; official p.12/24 timing interpretation; fresh printed check pending | Runtime stacks scale fixed non-hit damage | Live hand condition at chosen ability resolution; intentional Python/Ethereal ordering correction ([notes](../end_turn_conditions.md)) |
| Panache card | Python zero cost/three-stack application and imported text; fresh printed check pending | Five-stack application | Combined physical Powers leave hand, making later end-turn conditions eligible; one fresh row/Boss choice per eligible turn |
| Nirvana Power | Python Scry callback and imported text; official Block cap and deferred card-ability timing; fresh printed check pending | Runtime stacks scale Block | Nonempty Scry only, every discard subset, draw-lock independence and no Dexterity on ability Block |
| Nirvana card | Python cost one/one-stack grant and imported text; fresh printed check pending | Two-stack grant at the same cost | Combined physical Powers; Third Eye finishes Scry and cleanup before stacked ability Block |
| Tools of the Trade Power | Python inline Power and repeated draw-one/discard-one transition; imported start-turn text; fresh printed check pending | Runtime stacks repeat separate pairs | Post-opening draw, Reflex/After Image before next pair, draw locks and reshuffles; stacked printed timing remains qualified ([notes](../reaction_checkpoints.md)) |
| Tools of the Trade card | Python cost one/one-stack grant and imported text; fresh printed check pending | Cost zero, same grant | Physical Power copies combine; next-turn opening draw and sequential choices finish before Play resumes |
| Evolve Power | Python inline callback, recorded printed eligible-status correction and imported text; fresh printed check pending | Runtime stacks scale draws | Board-game-status tag only; excludes Curses/untagged options, respects draw lock and reshuffles, deferred until printed draws finish ([filter](../draw_event_filters.md)) |
| Evolve card | Python cost one/one-stack grant and imported text; fresh printed check pending | Cost zero, same grant | Combined physical copies, multiple eligible draws and parent Exhaust before additional draws |
| Fire Breathing Power | Python inline callback, recorded printed eligible-draw/row correction and imported text; fresh printed check pending | Runtime stacks scale fixed damage | Curses OR board-game-status tag, one row/Boss per event, excludes untagged options; printed draws finish before deferred targets ([notes](../draw_event_filters.md)) |
| Fire Breathing card | Python cost one/two-stack grant and imported text; fresh printed check pending | Three-stack grant, same cost | Combined physical copies, simultaneous Evolve abilities and multiple eligible draws; hit modifiers excluded |
| Deva Form Power | Python Miracle callback and imported start-turn icons; official post-draw/die start timing; fresh printed check pending | Runtime stacks scale token grant | Persistent capped Miracles; Python pre-draw timing corrected, Power surplus does not convert to Energy under the qualified reference convention ([notes](../miracles.md)) |
| Deva Form card | Python cost two/one-stack application and imported text; fresh printed check pending | Two stacks, same cost | Combined physical copies grant on later turns; repeated cap and ordinary Energy reset checked |
| Invincible player Power | Python `BGIntangible` cap/clear behavior and imported Apparition total-loss text; fresh printed check pending | Fixed one-stack policy | Shared HP budget, prior loss and reapplication; clear before next opening draw ([notes](../hp_loss_budgets.md)) |
| Apparition | Python one-Energy cap grant, Ethereal and Exhaust; imported text; fresh printed check pending | Removes Ethereal, same effect/cost | Enemy multi-hit protection through the round, physical Exhaust, expiry and unplayed-card cleanup without granting protection |

This list covers only entries in the Elixir registry. The frozen
`../python_inventory.json` remains the full completion scope. Missing rows are
unported, and recorded limitations must be included in the final completion audit.
