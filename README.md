# Spire RL vertical slice

A small deterministic combat simulator and shared semantic Transformer encoder for
Slay the Spire board game research. This is a mechanics experiment, not a full
implementation of the board game.

`spire_rl.game.definitions` contains the immutable types for cards, relics,
potions, enemies, triggers, and effects. The built-in data lives in separate
`spire_rl.game.content.cards`, `spire_rl.game.content.relics`, and
`spire_rl.game.content.scenarios` modules. Add new content there using the
shared types, or pass custom definitions to `new_game`. `spire_rl.game.state`
stores mutable combat values, card zones, and
an explicit RNG state. `spire_rl.game.engine` returns a cloned state for every
legal action; card and relic effects pass through one resolver. `spire_rl.encoding`
converts the same rules to typed mechanic tokens and scalar magnitudes for a
small PyTorch Transformer. Entity names are never tensorized.

`spire_rl.assets.board_game_mod` contains the upstream board-game mod's raw
English card, monster, relic, potion, event, power, orb, character, keyword,
and UI records plus runtime images. These are reference assets only; they are
not executable definitions and do not alter the small combat simulator. See
the [asset notes](spire_rl/assets/README.md) for provenance and refresh steps.

Verified playable conversions from those assets live in
[`spire_rl.game.content.board_game`](spire_rl/game/content/board_game/README.md).
They can be passed to `new_game` independently of the prototype content.
Board-game potions are passed to `new_game(potions=(...))` and consumed with
`UsePotion(index)`. Combat accepts multiple enemies through `new_game(enemies=...)`;
targeted card plays and common area damage and debuffs distinguish enemy members.
Other multi-enemy interactions are still being converted and verified.
The mapped Spore Cloud power covers solo combat; its multiplayer same-row
Vulnerable target remains in `known_gameplay_gaps.json`.
Map rooms can mark the source's emerald elite token. Entering that elite and
starting combat inserts two temporary Burn status cards into random draw-pile
positions after the opening hand is drawn. The map room and insertion effect
both have typed mechanic inputs. Winning the marked elite adds the Emerald Key
to the run. Elite relic rewards and revealed Merchant relics can instead be
traded for the Sapphire Key. The linked relic and key cannot both be taken. The
multi-player key timing remains pending. Ordinary progression into Act IV
requires all three keys. Act IV entry uses the source's fixed Rest, Shop,
Event/Elite, and Boss route; the third room is an Elite from Ascension 11.
The Boss room resolves the pinned Heart encounter with its Ascension variant.
Other Acts now keep shuffled boss encounter lists and draw the corresponding
Ascension-aware group when a Boss room is resolved. The mod's Ascension 13
second Act III boss follows the first victory through `start_second_boss`;
the run cannot leave Act III until the different second boss is defeated. The
typed rule exposes its threshold, Act, count, and distinctness to the encoder.
Python boss-list shuffle order does not match Java's exact seed permutation.

`spire_rl.game.run` handles a limited set of run transitions: acquiring cards
and potions, removing cards from the master deck, equipping relics, advancing
regions, entering rooms, resting or Smithing at campfires, and carrying run
resources into a combat. Rest and Smith require a campfire room and use its one
action. `recall_at_campfire` spends that action for the Ruby Key in a solo run.
`new_run(bottled_deck_indices=...)` marks physical master-deck copies that
purge and Transform pickers cannot select; indices follow the copies when
earlier cards are removed and stay with cards when they are upgraded.
`new_run(event_deck=...)` accepts an explicit physical Event sequence.
`new_run(event_deck_seed=...)` instead shuffles Act I's Event cards and replaces
the physical deck at each later Act. Ascension 3 adds its extra Events, and
`colorless_events_unlocked=True` adds Sensory Stone to Act III. These pools use
the pinned mod's Act registrations and the [board-game rulebook's physical card
counts](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf).
The [physical unlock-C report](https://boardgamegeek.com/thread/3636665/missing-c-events)
identifies Sensory Stone as an Act III Event. The Act III Ascension count then
suggests one Hallway Encounter there, despite the mod registering it twice;
that multiplicity remains an inference. Entering
an Event room draws its next card and automatically continues past skipped
first Exordium cards, preserving the room and floor. Without a supplied or
seeded deck, call `start_event` to reveal a card; an exhausted deck also leaves
a skipped Event pending for an explicit replacement. Dead Adventurer shows its
first-floor leave choice before the replacement draw.
Starting a character's Exordium run first uses the source's transition heal,
then loses one maximum HP from Ascension 2 and
inserts the source's Ascender's Bane at the top of the master deck from
Ascension 5. From Ascension 9 it starts one HP below the adjusted maximum.
Entering a later Act heals to full below Ascension 6, or heals 4 HP from
Ascension 6, capped at maximum HP. Entering Acts II and III also reshuffles the
remaining physical normal card rewards, including skipped cards, using a
separate deterministic run RNG; the rare reward deck keeps its order. The
transition rule and its affected deck are exposed to the encoder.
`offer_neow_starting_card` opens Neow's guaranteed first physical card choice.
After claiming or skipping it, `offer_neow_blessing` reveals one of the pinned
source's 20 three-option cards; `choose_neow_blessing` resolves the selected
tradeoff and reward through shared run effects and physical draw decks. The
source decoder's 21 reward characters have structured definitions, although
several are absent from the current 20-card blessing draw. The blessing draw
is deterministic from the run's separate Neow RNG, but does not reproduce
the Java RNG's exact seed-to-card permutation. The quick-start opening can
select Act II, III, or IV, grant its source Gold amount, and queue its physical
normal card choices with `start_neow_quick_start_opening`. Its boss relic chest
stage is available through
`start_neow_quick_start_boss_relics`, with one physical choice round for Act II
or two for Acts III and IV. Each round previews three boss relics and permits
one claim or a skip; the definition exposes its deck and quantities to the
encoder. Ordinary boss relic rewards also allow `skip_boss_relic_choice`;
their revealed relics remain at the bottom of the physical deck, and the
separate rare card reward remains available. The rare card reward can likewise
be declined with `skip_boss_card_choice` without consuming a card copy.
Relic and event rare-card offers share `skip_rare_card_choice`, which also
leaves their revealed physical cards in the reward deck.
`skip_event_card_choice` declines a revealed event card without consuming its
physical copy; this includes the Library's Read choice.
Claiming Note for Yourself's foreign-character card removes its physical copy
from that character's normal or rare reward deck. The pinned video-game mod's
removal helper instead targets the player's own pool, so this follows the
board game's physical reward rule.
`resolve_neow_quick_start_transform` handles the optional intervening
transform; the source's picker permits purgeable Curses
here, while ordinary transforms exclude them. `start_neow_quick_start_die`
reveals each of the source's 1, 3, or 5 quick-start rolls, and
`resolve_neow_quick_start_die` applies its six possible rewards through the
existing run choices. `offer_neow_quick_start_potion` then draws the source's
single potion reward. `start_neow_quick_start_relics` and
`next_neow_quick_start_relic` draw the following 2, 4, or 6 shared-deck relics,
resolving each acquisition before the next draw. The following 1 or 2 rare
three-card offers use `start_neow_quick_start_rare_cards` and
`next_neow_quick_start_rare_card_round`. The die uses the run's
deterministic monster RNG, but does not reproduce Java's exact seed-to-face
sequence. `start_neow_quick_start_later_cards` queues the extra normal card
packs after the boss chest: none for Act II, three for Act III, and five for
Act IV. `resolve_neow_quick_start_removal` then applies the source's zero,
one, or two-card removal choice, including purgeable Curses.
`resolve_neow_quick_start_upgrades` then upgrades up to 2, 4, or 6 eligible
cards. `enter_neow_quick_start_merchant` opens the existing physical shop
inventory after the upgrades. `leave_neow_quick_start_merchant` jumps to the
selected Act with its encounter decks; Act IV also grants all three typed Act
keys and enters its Rest room. The quick-start sequence is playable end to end.
Exact Java RNG streams and presentation transitions remain outside this slice.
`start_neow_daily_blessing` handles daily Neow entry with no modifiers,
Heirloom, Allstar, Shiny, Cursed, Specialized, or Sealed Deck. Heirloom draws from the physical
Boss relic deck, following the board-game Daily Climb rule; the pinned mod
instead draws a non-boss relic. Allstar gains five cards from the physical
colorless deck, following the board-game rule; the pinned mod only displays
them in this event branch. Shiny gains five cards from the physical rare
reward deck. Cursed gains two cards from the physical Curse deck. Prismatic
Shard starts with its special relic and applies its Orb capacity; mixed
normal Card Rewards draw one card from each of three different chosen character
or colorless decks. Each preview retains its physical source for claiming or
skipping. Boss rare rewards likewise draw from three distinct chosen character
rare decks before revealing, and a claim removes only its source copy.
Three-card rare offers granted by Events use the same source rule. N'loth's
relic trade pays its hidden relic before the mixed offer; its potion trade
still draws one random rare card directly. Enchiridion's five-card interaction
is explicitly unresolved because it asks for
five previews while the modifier requires different character decks, of which
there are four. Terminal loses one HP at the end of each won combat, before
rewards; a lethal loss
ends the run without granting those rewards. Night Terrors prevents Rest at
campfires while leaving other campfire actions available. Deadly Events loses
two HP after each Event, including an Event with combat, once its rewards are
resolved. `finish_daily_event` closes any Event that leaves a reward choice
pending. Insanity queues one random master-deck Transform after each won
combat; `resolve_daily_random_transform` may be used at any point in that
combat's reward window and must be resolved before the next room or combat.
Uncertain Future keeps map-token rooms face down until entered;
`observable_map_rooms` exposes room visibility without leaking hidden room
types, while the simulator retains the true map for movement and replay.
Transformed replaces each ordinary Card Reward icon with a skippable chosen
Transform, using the same physical reward deck and non-Curse eligibility as
other Transforms. `claim_transform_reward` and `skip_transform_reward` resolve
these offers before leaving the room. Rare and colorless card rewards are
unaffected. Vintage replaces the default Card Reward after ordinary Encounter
rooms with one physical relic draw. Elite and Boss rewards are unaffected.
Specialized displays five copies
of a supplied random-card outcome without acquiring them. With Sealed Deck,
Specialized instead acquires five copies of that card before the Sealed offer.
The random-card distribution is unresolved. Sealed Deck consumes explicit rarity outcomes to
draw 30 distinct cards from rotating physical normal and rare reward decks;
`choose_neow_daily_sealed_cards` adds ten selected cards to the master deck.
The source uses the base game's rarity roll, whose distribution is unresolved
here. Specialized combined with Draft remains unsupported.
`finish_neow_daily_blessing`
closes the entry after its pending acquisition or display. Other daily
modifier rewards remain pending.

The run resolver also handles effects such as Omamori, Parasite, Old Coin, Ssserpent
Head, Regal Pillow, Peace Pipe, Coffee Dripper, Fusion Hammer, Empty Cage,
Molten Egg, Toxic Egg, and Sozu. Old Coin grants 10 Gold and is consumed on
equip, following its board-game text; a Merchant or Courier offer discards it
and draws again without adding the mod's display marker to owned relics,
including when the Merchant opens inside an Event room. The
pinned mod's equip callback grants the Gold but leaves the printed discard as
a TODO. Obtained relics leave their
physical reward deck, resolving the pinned mod's acquisition TODO. Potion
inventory defaults
to three slots and can be configured for the [board game's reduced-limit modifier](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf); a full solo
inventory can skip a gain or replace an owned potion.
Matching board-game encounter rewards are queued when a run combat ends;
ordinary and Elite rooms also offer the default physical Card Reward, while
Boss rooms use their separate rare card and Boss relic rewards. A Daily
Transformed run replaces that default Card Reward with a Transform.
Relics can be claimed before independent Gold, Potion, and Upgrade rewards;
those offers remain pending until individually resolved.

Multi-enemy encounters can start from a tuple of enemies and supply their group
key at combat start. This is not
yet a full map, reward, shop, or campfire simulation. The run
transitions raise for effect types they cannot resolve.

```bash
uv sync --extra test
uv run pytest -q
```

```python
from spire_rl.game import new_game, legal_actions, step
from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.game import CARDS, LUCKY_SHIELD

state = new_game(seed=42, relics=(LUCKY_SHIELD,))
next_state = step(state, legal_actions(state)[0])
encoder = SemanticEntityEncoder()
card_embedding = encoder(CARDS["strike"])       # shape: (64,)
relic_embedding = encoder(LUCKY_SHIELD)           # shape: (64,)

from spire_rl.assets import load_catalog
raw_card_strings = load_catalog("cards")
raw_bestiary = load_catalog("monsters")
```

The encoder is untrained. The next milestone is the Elixir simulator port and
replay parity with the Python reference. The supervised mechanics experiment
follows the port, ahead of the state encoder, masked policy/value heads, search,
and self-play. All model training will run in Elixir. See the
[project specification](PROJECT_SPEC.md) for the deployment and training decisions.
