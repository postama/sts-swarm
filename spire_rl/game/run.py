"""Run-level transitions for the master deck, relic acquisition, and resources."""

from __future__ import annotations

from collections import Counter
from dataclasses import dataclass, field, replace

from .definitions import (ActKey, BoardGameClass, CardDefinition, CardKind, CardRarity, CardTag, DailyModifier, Effect, EffectType, EncounterDefinition, EncounterRewardDefinition, EnemyDefinition, EventDefinition,
                          EventOptionDefinition, PotionDefinition, RelicDefinition, RoomKind, RunMode, RunRegion,
                          Target, Trigger)
from .curse_deck import draw_curse_keys, shuffled_curse_deck
from .engine import new_game
from .potion_deck import draw_potion_key, potion_from_draw_key, shuffled_potion_deck
from .relic_deck import draw_relic_key, remove_relic_copy, shuffled_relic_deck
from .boss_relic_deck import (BOSS_RELIC_OFFER_SIZE, draw_boss_relic_key,
                              shuffled_boss_relic_deck)
from .rare_reward_deck import (draw_rare_offer, remove_rare_reward_copy,
                               shuffled_rare_reward_deck)
from .normal_reward_deck import (draw_normal_offer, draw_normal_offer_with_origins,
                                 remove_normal_reward_copy,
                                shuffled_normal_reward_deck, take_normal_reward_draw)
from .card_reward_source import CardRewardSource
from .colorless_reward_deck import (draw_colorless_offer,
                                    remove_colorless_reward_copy,
                                    shuffled_colorless_reward_deck)
from .encounter_deck import (shuffled_boss_encounter_deck,
                             shuffled_encounter_decks)
from .event_deck import shuffled_event_deck
from .ascension_boss import ASCENSION_DOUBLE_BOSS
from .act_reward_shuffle import ACT_CARD_REWARD_SHUFFLE
from .daily_modifiers import DAILY_MODIFIER_DEFINITIONS
from .combat_rewards import DEFAULT_COMBAT_CARD_REWARD
from .run_map import (BURNING_ELITE_EFFECT, EMERALD_KEY_REWARD_EFFECT,
                      MapRoomObservation, RunMap, ending_map)
from .shop import ShopCardOffer, ShopRelicOffer, ShopPotionOffer, shop_card_price
from .shop_prices import RELIC_PRICES, POTION_PRICES
from .state import GameState
from .rng import RNG
from .campfire import CAMPFIRE_RECALL
from .act_keys import ACT_FOUR_GATE, SAPPHIRE_KEY_EFFECT
from .ascension_start import (ASCENDERS_BANE_START, ASCENSION_START_HP_BELOW_MAX,
                              ASCENSION_START_MAX_HP_LOSS,
                              ASCENSION_TRANSITION_HEAL)
from .neow import (NEOW_QUICK_START_DIE_FACES, NEOW_QUICK_START_OPENINGS,
                   NEOW_QUICK_START_POTION,
                   NEOW_QUICK_START_RELICS,
                   NEOW_QUICK_START_BOSS_CHESTS,
                   NEOW_QUICK_START_RARE_CARDS,
                   NEOW_QUICK_START_LATER_CARDS,
                   NEOW_QUICK_START_REMOVAL,
                   NEOW_QUICK_START_UPGRADES,
                   NEOW_QUICK_START_MERCHANT,
                   NEOW_QUICK_START_DESTINATIONS,
                   NEOW_QUICK_START_TRANSFORM,
                   NEOW_DAILY_HEIRLOOM,
                   NEOW_DAILY_ALLSTAR,
                   NEOW_DAILY_SHINY,
                   NEOW_DAILY_CURSED,
                   NEOW_DAILY_SPECIALIZED,
                   NEOW_DAILY_SPECIALIZED_WITH_SEALED,
                   NEOW_DAILY_SEALED_DECK,
                   NeowOption,
                   draw_neow_blessing)


@dataclass(frozen=True, slots=True)
class RunState:
    deck: tuple[str, ...]
    cards: dict[str, CardDefinition]
    player_hp: int
    player_max_hp: int
    gold: int = 0
    relics: tuple[RelicDefinition, ...] = ()
    potions: tuple[PotionDefinition, ...] = ()
    region: RunRegion = RunRegion.EXORDIUM
    bottled_deck_indices: frozenset[int] = frozenset()
    current_room: RoomKind | None = None
    campfire_action_used: bool = False
    relic_charges: tuple[int | None, ...] = ()
    potion_capacity: int = 3
    potion_deck: tuple[str, ...] = ()
    pending_potions: tuple[PotionDefinition, ...] = ()
    potion_catalog: dict[str, PotionDefinition] | None = None
    pending_potion_rewards: tuple[PotionDefinition, ...] = ()
    orb_slots: int = 3
    curse_deck: tuple[str, ...] = ()
    curse_catalog: dict[str, CardDefinition] | None = None
    relic_deck: tuple[str, ...] = ()
    boss_relic_deck: tuple[str, ...] = ()
    relic_catalog: dict[str, RelicDefinition] | None = None
    pending_relic_rewards: tuple[str, ...] = ()
    pending_sapphire_key: bool = False
    pending_sapphire_relic_index: int | None = None
    pending_boss_relic_options: tuple[str, ...] = ()
    pending_boss_card_options: tuple[str, ...] = ()
    pending_boss_card_preview_keys: tuple[str, ...] = ()
    pending_boss_card_sources: tuple[CardRewardSource, ...] = ()
    pending_relic_reward_source: RelicDefinition | str | None = None
    run_map: RunMap | None = None
    map_position: str | None = None
    map_revealed_positions: frozenset[str] = frozenset()
    character: BoardGameClass | None = None
    rare_reward_deck: tuple[str, ...] = ()
    reward_card_catalog: dict[str, CardDefinition] | None = None
    pending_rare_card_options: tuple[str, ...] = ()
    pending_rare_card_must_choose: bool = False
    pending_rare_card_preview_keys: tuple[str, ...] = ()
    pending_rare_card_sources: tuple[CardRewardSource, ...] = ()
    normal_reward_deck: tuple[str, ...] = ()
    normal_reward_rng_state: int = 0
    pending_normal_card_packs: int = 0
    pending_transform_rewards: int = 0
    pending_normal_card_options: tuple[str, ...] = ()
    pending_normal_card_preview_keys: tuple[str, ...] = ()
    pending_normal_card_sources: tuple[CardRewardSource, ...] = ()
    pending_normal_card_rare_flags: tuple[bool, ...] = ()
    pending_event_card_options: tuple[str, ...] = ()
    pending_event_card_preview_keys: tuple[str, ...] = ()
    pending_event_card_reward_character: BoardGameClass | None = None
    pending_event_card_rare_flags: tuple[bool, ...] = ()
    colorless_reward_deck: tuple[str, ...] = ()
    pending_colorless_card_packs: int = 0
    pending_colorless_card_options: tuple[str, ...] = ()
    pending_gold_rewards: tuple[int, ...] = ()
    pending_upgrade_rewards: int = 0
    monster_variant_pools: dict[str, tuple[int, ...]] = field(default_factory=dict)
    monster_rng_state: int = 0
    event_deck: tuple[str, ...] = ()
    event_discard: tuple[str, ...] = ()
    event_deck_rng_state: int = 0
    event_deck_auto_refresh: bool = False
    colorless_events_unlocked: bool = False
    event_catalog: dict[str, EventDefinition] | None = None
    active_event: EventDefinition | None = None
    event_resolved: bool = False
    event_replacement_pending: bool = False
    event_replacement_skipped_keys: frozenset[str] = frozenset()
    daily_event_completion_pending: bool = False
    event_rng_state: int = 0
    event_revealed_card_indices: tuple[int, ...] = ()
    event_revealed_relic_index: int | None = None
    event_hidden_relic_index: int | None = None
    event_stage: str | None = None
    event_die_success: bool | None = None
    event_die_rolls: tuple[int, ...] = ()
    event_die_face: int | None = None
    used_event_die_relic_effects: frozenset[EffectType] = frozenset()
    player_block: int = 0
    pending_event_relic_key: str | None = None
    pending_event_relic_followup: tuple[Effect, ...] = ()
    pending_drawn_curse_key: str | None = None
    pending_event_encounter: EncounterDefinition | None = None
    pending_event_encounter_reward: EncounterRewardDefinition | None = None
    ascension: int = 0
    normal_encounter_deck: tuple[str, ...] = ()
    elite_encounter_deck: tuple[str, ...] = ()
    boss_encounter_deck: tuple[str, ...] = ()
    bosses_defeated_in_region: int = 0
    pending_second_boss: bool = False
    first_boss_encounter_key: str | None = None
    second_boss_encounter_key: str | None = None
    encounter_catalog: dict[str, EncounterDefinition] | None = None
    encounter_rng_state: int = 0
    floor_number: int = 1
    other_normal_reward_decks: dict[BoardGameClass, tuple[str, ...]] | None = None
    other_rare_reward_decks: dict[BoardGameClass, tuple[str, ...]] | None = None
    shop_purge_used: bool = False
    shop_cards: tuple[ShopCardOffer, ...] = ()
    shop_relics: tuple[ShopRelicOffer, ...] = ()
    shop_potions: tuple[ShopPotionOffer, ...] = ()
    shop_open: bool = False
    shop_access: bool = False
    neow_starting_card_offered: bool = False
    neow_blessing_offered: bool = False
    neow_blessing_options: tuple[NeowOption, ...] = ()
    neow_curse_wait_for_rewards: bool = False
    neow_rng_state: int = 0
    neow_boss_relic_rounds_remaining: int = 0
    neow_boss_relic_stage_started: bool = False
    neow_quick_start_target: RunRegion | None = None
    neow_quick_start_transform_resolved: bool = False
    neow_die_started: bool = False
    neow_die_rounds_remaining: int = 0
    neow_die_face: int | None = None
    neow_quick_start_potion_offered: bool = False
    neow_quick_start_relics_started: bool = False
    neow_quick_start_relics_remaining: int = 0
    neow_quick_start_rare_started: bool = False
    neow_quick_start_rare_rounds_remaining: int = 0
    neow_quick_start_later_cards_started: bool = False
    neow_quick_start_removal_resolved: bool = False
    neow_quick_start_upgrades_resolved: bool = False
    neow_quick_start_merchant_entered: bool = False
    neow_quick_start_completed: bool = False
    act_keys: frozenset[ActKey] = frozenset()
    run_mode: RunMode = RunMode.STANDARD
    neow_daily_blessing_started: bool = False
    neow_daily_blessing_resolved: bool = False
    neow_daily_preview_cards: tuple[str, ...] = ()
    neow_daily_sealed_options: tuple[str, ...] = ()
    daily_modifiers: frozenset[DailyModifier] = frozenset()
    daily_rng_state: int = 0
    pending_daily_random_transforms: int = 0


def _ascension_transition_heal_effect(ascension: int) -> Effect:
    return (ASCENSION_TRANSITION_HEAL.at_or_above_threshold
            if ascension >= ASCENSION_TRANSITION_HEAL.minimum_ascension
            else ASCENSION_TRANSITION_HEAL.below_threshold)


def _healed_hp(current_hp: int, max_hp: int, effect: Effect) -> int:
    if effect.type == EffectType.HEAL:
        return min(max_hp, current_hp + effect.amount)
    if effect.type == EffectType.HEAL_TO_MAX_HP:
        return max_hp
    raise ValueError("HP restoration requires a healing effect")


def new_run(deck: tuple[str, ...], cards: dict[str, CardDefinition], *,
            player_hp: int, player_max_hp: int | None = None,
            bottled_deck_indices: frozenset[int] = frozenset(),
            gold: int = 0, relics: tuple[RelicDefinition, ...] = (),
            potions: tuple[PotionDefinition, ...] = (),
            region: RunRegion = RunRegion.EXORDIUM,
            relic_charges: tuple[int | None, ...] | None = None,
            potion_capacity: int = 3,
            potion_seed: int = 0,
            potion_deck: tuple[str, ...] | None = None,
            potion_catalog: dict[str, PotionDefinition] | None = None,
            orb_slots: int = 3,
            curse_seed: int = 0,
            curse_deck: tuple[str, ...] | None = None,
            curse_catalog: dict[str, CardDefinition] | None = None,
            relic_seed: int = 0,
            relic_deck: tuple[str, ...] | None = None,
            boss_relic_seed: int = 0,
            boss_relic_deck: tuple[str, ...] | None = None,
            relic_catalog: dict[str, RelicDefinition] | None = None,
            run_map: RunMap | None = None,
            character: BoardGameClass | None = None,
            rare_reward_seed: int = 0,
            rare_reward_deck: tuple[str, ...] | None = None,
            normal_reward_seed: int = 0,
            normal_reward_deck: tuple[str, ...] | None = None,
            colorless_reward_seed: int = 0,
            colorless_reward_deck: tuple[str, ...] | None = None,
            reward_card_catalog: dict[str, CardDefinition] | None = None,
            monster_seed: int = 0,
            event_seed: int = 0,
            event_deck: tuple[str, ...] | None = None,
            event_deck_seed: int | None = None,
            colorless_events_unlocked: bool = False,
            event_catalog: dict[str, EventDefinition] | None = None,
            neow_seed: int = 0,
            encounter_seed: int = 0,
            ascension: int = 0,
            normal_encounter_deck: tuple[str, ...] | None = None,
            elite_encounter_deck: tuple[str, ...] | None = None,
            boss_encounter_deck: tuple[str, ...] | None = None,
            encounter_catalog: dict[str, EncounterDefinition] | None = None,
            floor_number: int = 1,
            other_normal_reward_decks: dict[BoardGameClass, tuple[str, ...]] | None = None,
            other_rare_reward_decks: dict[BoardGameClass, tuple[str, ...]] | None = None,
            player_block: int = 0,
            act_keys: frozenset[ActKey] = frozenset(),
            run_mode: RunMode = RunMode.STANDARD,
            daily_modifiers: frozenset[DailyModifier] = frozenset(),
            daily_seed: int = 0) -> RunState:
    from .content.board_game.potions import POTIONS
    from .content.board_game.cards import CARDS as BOARD_GAME_CARDS
    from .content.board_game.relics import RELICS
    from .content.board_game.events import EVENTS
    from .content.board_game.encounters import ENCOUNTERS
    from .content.board_game.cards import (CLUMSY, DECAY, DOUBT, INJURY,
                                            PAIN, PARASITE, REGRET, SHAME,
                                            WRITHE)

    if player_max_hp is None:
        player_max_hp = player_hp
    if (player_hp <= 0 or player_max_hp < player_hp or gold < 0
            or any(key not in cards for key in deck)
            or not isinstance(region, RunRegion)
            or not isinstance(run_mode, RunMode)
            or type(potion_capacity) is not int or potion_capacity <= 0
            or len(potions) > potion_capacity
            or type(orb_slots) is not int or orb_slots < 0
            or type(player_block) is not int or player_block < 0
            or type(floor_number) is not int or floor_number < 1):
        raise ValueError("invalid run resources or master deck")
    if (not isinstance(bottled_deck_indices, frozenset)
            or any(type(index) is not int or not 0 <= index < len(deck)
                   for index in bottled_deck_indices)):
        raise ValueError("bottled card indices must identify master-deck copies")
    if type(ascension) is not int or not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    if (not isinstance(daily_modifiers, frozenset)
            or any(not isinstance(modifier, DailyModifier)
                   for modifier in daily_modifiers)
            or (daily_modifiers and run_mode != RunMode.DAILY)):
        raise ValueError("daily modifiers need a daily run and typed modifier set")
    if (not isinstance(act_keys, frozenset)
            or any(not isinstance(key, ActKey) for key in act_keys)):
        raise ValueError("act keys must be a set of typed keys")
    ascension_start = (character is not None and region == RunRegion.EXORDIUM
                       and floor_number == 1)
    if ascension_start:
        player_hp = _healed_hp(player_hp, player_max_hp,
                               _ascension_transition_heal_effect(ascension))
    if (ascension_start
            and ascension >= ASCENSION_START_MAX_HP_LOSS.minimum_ascension):
        player_max_hp -= ASCENSION_START_MAX_HP_LOSS.amount
        if player_max_hp <= 0:
            raise ValueError("starting maximum HP must remain positive")
        player_hp = min(player_hp, player_max_hp)
    if (ascension_start
            and ascension >= ASCENDERS_BANE_START.minimum_ascension):
        bane = ASCENDERS_BANE_START.card
        if bane.key in cards and cards[bane.key] != bane:
            raise ValueError("starting Curse key has a different definition")
        cards = {**cards, bane.key: bane}
        deck = (bane.key, *deck)
        bottled_deck_indices = frozenset(index + 1
                                         for index in bottled_deck_indices)
    if (ascension_start
            and ascension >= ASCENSION_START_HP_BELOW_MAX.minimum_ascension):
        player_hp = player_max_hp - ASCENSION_START_HP_BELOW_MAX.amount
        if player_hp <= 0:
            raise ValueError("starting HP must remain positive")
    if relic_charges is None:
        relic_charges = tuple(relic.initial_charges for relic in relics)
    if potion_deck is None:
        potion_deck = shuffled_potion_deck(potion_seed)
    if potion_catalog is None:
        potion_catalog = POTIONS
    if curse_deck is None:
        curse_deck = shuffled_curse_deck(curse_seed)
    if curse_catalog is None:
        curse_catalog = {card.key: card for card in
                         (INJURY, CLUMSY, PARASITE, REGRET, WRITHE,
                          DOUBT, PAIN, SHAME, DECAY)}
    if relic_deck is None:
        relic_deck = shuffled_relic_deck(relic_seed)
    if boss_relic_deck is None:
        boss_relic_deck = shuffled_boss_relic_deck(boss_relic_seed)
    if relic_catalog is None:
        relic_catalog = RELICS
    if encounter_catalog is None:
        encounter_catalog = ENCOUNTERS
    if (event_deck_seed is not None
            and (type(event_deck_seed) is not int or event_deck is not None)):
        raise ValueError("automatic Event deck needs a seed and no explicit deck")
    if type(colorless_events_unlocked) is not bool:
        raise ValueError("colorless Event unlock must be a boolean")
    event_deck_rng = RNG(event_deck_seed if event_deck_seed is not None else 0)
    if event_deck is None:
        event_deck = (shuffled_event_deck(region, ascension, event_deck_rng,
                     colorless_unlocked=colorless_events_unlocked)
                      if event_deck_seed is not None else ())
    if event_catalog is None:
        event_catalog = EVENTS
    if (not isinstance(event_catalog, dict)
            or type(event_deck) is not tuple
            or any(type(key) is not str or key not in event_catalog
                   for key in event_deck)
            or any(type(key) is not str
                   or not isinstance(event, EventDefinition) or key != event.key
                   for key, event in event_catalog.items())):
        raise ValueError("event deck needs defined Event cards")
    encounter_rng = RNG(encounter_seed)
    monster_rng = RNG(monster_seed)
    generated_bosses = shuffled_boss_encounter_deck(region, monster_rng)
    generated_normal, generated_elite = shuffled_encounter_decks(
        region, ascension, encounter_rng)
    if normal_encounter_deck is None:
        normal_encounter_deck = generated_normal
    if elite_encounter_deck is None:
        elite_encounter_deck = generated_elite
    if boss_encounter_deck is None:
        boss_encounter_deck = generated_bosses
    if (any(key not in encounter_catalog for key in normal_encounter_deck)
            or any(key not in encounter_catalog for key in elite_encounter_deck)
            or any(key not in encounter_catalog for key in boss_encounter_deck)):
        raise ValueError("encounter deck needs defined encounters")
    if character is not None and not isinstance(character, BoardGameClass):
        raise ValueError("invalid board-game character")
    if rare_reward_deck is None:
        rare_reward_deck = (shuffled_rare_reward_deck(character, rare_reward_seed)
                            if character is not None else ())
    normal_reward_rng = RNG(normal_reward_seed)
    if normal_reward_deck is None:
        normal_reward_deck = (shuffled_normal_reward_deck(
            character, normal_reward_seed, rng=normal_reward_rng)
            if character is not None else ())
    if other_normal_reward_decks is None:
        other_normal_reward_decks = {
            color: shuffled_normal_reward_deck(color, normal_reward_seed + int(color))
            for color in BoardGameClass if color != character}
    if other_rare_reward_decks is None:
        other_rare_reward_decks = {
            color: shuffled_rare_reward_deck(color, rare_reward_seed + int(color))
            for color in BoardGameClass if color != character}
    if (set(other_normal_reward_decks) != set(other_rare_reward_decks)
            or any(not isinstance(color, BoardGameClass) or color == character
                   for color in other_normal_reward_decks)
            or any(type(deck) is not tuple or not deck or
                   any(not isinstance(key, str) or not key for key in deck)
                   for deck in (*other_normal_reward_decks.values(),
                                *other_rare_reward_decks.values()))):
        raise ValueError("other character reward decks need matching physical card pools")
    if colorless_reward_deck is None:
        colorless_reward_deck = shuffled_colorless_reward_deck(colorless_reward_seed)
    if reward_card_catalog is None:
        reward_card_catalog = BOARD_GAME_CARDS
    if any(not isinstance(key, str) or not key for key in rare_reward_deck):
        raise ValueError("rare reward deck must contain card keys")
    if any(not isinstance(key, str) or not key for key in normal_reward_deck):
        raise ValueError("normal reward deck must contain card keys")
    if any(not isinstance(key, str) or not key for key in colorless_reward_deck):
        raise ValueError("colorless reward deck must contain card keys")
    if any(key not in curse_catalog or curse_catalog[key].kind != CardKind.CURSE
           for key in curse_deck):
        raise ValueError("curse deck needs defined Curse cards")
    if not potion_deck or any(not isinstance(key, str) or not key for key in potion_deck):
        raise ValueError("potion deck must contain potion keys")
    if not relic_deck or any(not isinstance(key, str) or not key for key in relic_deck):
        raise ValueError("relic deck must contain relic keys")
    if not boss_relic_deck or any(not isinstance(key, str) or not key for key in boss_relic_deck):
        raise ValueError("boss relic deck must contain relic keys")
    if run_map is not None and not isinstance(run_map, RunMap):
        raise ValueError("run map must be a RunMap")
    if (len(relic_charges) != len(relics)
            or any((charge is None) != (relic.initial_charges is None)
                   or (charge is not None
                       and (type(charge) is not int
                            or not 0 <= charge <= relic.initial_charges
                            or (charge == 0 and relic.consumed_when_charges_deplete)))
                   for relic, charge in zip(relics, relic_charges))):
        raise ValueError("relic charges must match owned relics")
    return RunState(tuple(deck), cards.copy(), player_hp, player_max_hp,
                    gold, tuple(relics), tuple(potions), region,
                    bottled_deck_indices=bottled_deck_indices,
                    relic_charges=tuple(relic_charges),
                    potion_capacity=potion_capacity,
                    potion_deck=tuple(potion_deck),
                    potion_catalog=potion_catalog.copy(), orb_slots=orb_slots,
                    curse_deck=tuple(curse_deck),
                    curse_catalog=curse_catalog.copy(),
                    relic_deck=tuple(relic_deck),
                    boss_relic_deck=tuple(boss_relic_deck),
                    relic_catalog=relic_catalog.copy(),
                    run_map=run_map,
                    map_position=run_map.start if run_map else None,
                    map_revealed_positions=(frozenset({run_map.start})
                                            if run_map else frozenset()),
                    character=character,
                    rare_reward_deck=tuple(rare_reward_deck),
                    normal_reward_deck=tuple(normal_reward_deck),
                    normal_reward_rng_state=normal_reward_rng.state,
                    colorless_reward_deck=tuple(colorless_reward_deck),
                    reward_card_catalog=reward_card_catalog.copy(),
                    monster_rng_state=monster_rng.state,
                    event_deck=event_deck,
                    event_deck_rng_state=event_deck_rng.state,
                    event_deck_auto_refresh=event_deck_seed is not None,
                    colorless_events_unlocked=colorless_events_unlocked,
                    event_catalog=event_catalog.copy(),
                    event_rng_state=RNG(event_seed).state,
                    neow_rng_state=RNG(neow_seed).state,
                    ascension=ascension,
                    normal_encounter_deck=tuple(normal_encounter_deck),
                    elite_encounter_deck=tuple(elite_encounter_deck),
                    boss_encounter_deck=tuple(boss_encounter_deck),
                    encounter_catalog=encounter_catalog.copy(),
                    encounter_rng_state=encounter_rng.state,
                    floor_number=floor_number,
                    other_normal_reward_decks=other_normal_reward_decks.copy(),
                    other_rare_reward_decks=other_rare_reward_decks.copy(),
                    player_block=player_block, act_keys=act_keys,
                    run_mode=run_mode, daily_modifiers=daily_modifiers,
                    daily_rng_state=RNG(daily_seed).state)


def _take_run_normal_damage(state: RunState, damage: int) -> RunState:
    blocked = min(state.player_block, damage)
    return replace(state, player_block=state.player_block - blocked,
                   player_hp=max(0, state.player_hp - (damage - blocked)))


def _preview_obtained_card_key(state: RunState, card: CardDefinition) -> str:
    """Apply source onPreviewObtainCard upgrades without spending Egg charges."""
    for relic, charges in zip(state.relics, state.relic_charges):
        if (card.kind in relic.upgrade_obtained_kinds
                and charges is not None and charges > 0
                and card.upgrade is not None):
            return card.upgrade.key
    return card.key


def _event_card_preview_keys(state: RunState, keys: tuple[str, ...]) -> tuple[str, ...]:
    catalog = state.reward_card_catalog or {}
    if any(key not in catalog for key in keys):
        raise NotImplementedError("event card preview has no playable definition")
    return tuple(_preview_obtained_card_key(state, catalog[key]) for key in keys)


def _has_normal_reward_capacity(state: RunState, count: int) -> bool:
    # An upper bound from deck sizes keeps legal choices independent of draw order.
    return count == 0 or (bool(state.normal_reward_deck)
                          and count <= len(state.normal_reward_deck) + len(state.rare_reward_deck))


def _elite_reward_upgrades_cards(state: RunState) -> bool:
    return state.current_room == RoomKind.ELITE and state.region >= RunRegion.CITY


def _effect_excludes_run_character(state: RunState, effect: Effect) -> bool:
    return effect.excludes_character is not None and state.character == effect.excludes_character


def _resolve_run_effect(state: RunState, effect: Effect, *,
                        reward_source: RelicDefinition | str | None = None,
                        chance_card_key: str | None = None,
                        rare_reward_sources: tuple[BoardGameClass, ...] | None = None) -> RunState:
    if _effect_excludes_run_character(state, effect):
        return state
    if effect.required_selected_card_rarity is not None:
        raise ValueError("selected-card rarity requires an event choice")
    if effect.required_event_die_success is not None:
        raise ValueError("event die condition requires an event choice")
    if effect.target != Target.SELF:
        raise NotImplementedError("run effect must target the player")
    if (effect.requires_purgeable_master_deck_card
            and not _eligible_removal_indices(state)):
        return state
    if effect.type == EffectType.ROLL_EVENT_DIE:
        rng = RNG(state.event_rng_state)
        abilities = {active.type for relic in state.relics
                     for active in relic.active_effects}

        def wins(roll: int) -> bool:
            return (roll >= effect.amount
                    or (roll == effect.amount - 1
                        and EffectType.ADJUST_DIE_UP in abilities)
                    or (roll == 1 and EffectType.ADJUST_DIE_DOWN in abilities))

        first = int(rng.random() * 6) + 1
        rolls = (first,)
        success = wins(first)
        if not success and EffectType.REROLL_DIE in abilities:
            second = int(rng.random() * 6) + 1
            rolls += (second,)
            success = wins(second)
        return replace(state, event_rng_state=rng.state,
                       event_die_rolls=state.event_die_rolls + rolls,
                       event_die_face=rolls[-1], event_die_success=success)
    if effect.type in (EffectType.ROLL_EVENT_DIE_FACE, EffectType.REROLL_DIE):
        if (state.active_event is None or state.current_room != RoomKind.EVENT
                or (effect.type == EffectType.REROLL_DIE
                    and state.event_die_face is None)):
            raise ValueError("event die face requires an active event roll")
        rng = RNG(state.event_rng_state)
        face = int(rng.random() * 6) + 1
        return replace(state, event_rng_state=rng.state,
                       event_die_rolls=state.event_die_rolls + (face,),
                       event_die_face=face, event_die_success=None)
    if effect.type in (EffectType.ADJUST_DIE_UP, EffectType.ADJUST_DIE_DOWN):
        if (state.active_event is None or state.current_room != RoomKind.EVENT
                or state.event_die_face is None):
            raise ValueError("event die adjustment requires a visible face")
        step = 1 if effect.type == EffectType.ADJUST_DIE_UP else -1
        return replace(state, event_die_face=(state.event_die_face - 1 + step) % 6 + 1,
                       event_die_success=None)
    if effect.type == EffectType.LOSE_HP:
        return replace(state, player_hp=max(0, state.player_hp - effect.amount))
    if effect.type == EffectType.TAKE_NORMAL_DAMAGE:
        return _take_run_normal_damage(state, effect.amount)
    if effect.type == EffectType.TAKE_NORMAL_DAMAGE_PER_MAX_HP:
        return _take_run_normal_damage(state,
                                       max(1, state.player_max_hp // effect.amount))
    if effect.type == EffectType.HEAL:
        return replace(state, player_hp=_healed_hp(
            state.player_hp, state.player_max_hp, effect))
    if effect.type == EffectType.HEAL_TO_MAX_HP:
        return replace(state, player_hp=_healed_hp(
            state.player_hp, state.player_max_hp, effect))
    if effect.type == EffectType.GAIN_ACT_KEY:
        assert effect.act_key is not None
        return replace(state, act_keys=state.act_keys | {effect.act_key})
    if effect.type == EffectType.SET_MAX_HP:
        return replace(state, player_max_hp=effect.amount,
                       player_hp=min(state.player_hp, effect.amount))
    if effect.type == EffectType.GAIN_GOLD:
        if any(any(passive.type == EffectType.PREVENT_GOLD_GAIN
                   for passive in relic.passive_effects)
               for relic in state.relics):
            return state
        return replace(state, gold=state.gold + effect.amount)
    if effect.type == EffectType.LOSE_GOLD:
        if state.gold < effect.amount:
            raise ValueError("insufficient gold for run effect")
        return replace(state, gold=state.gold - effect.amount)
    if effect.type == EffectType.LOSE_GOLD_UP_TO:
        return replace(state, gold=max(0, state.gold - effect.amount))
    if effect.type == EffectType.LOSE_ALL_GOLD:
        return replace(state, gold=0)
    if effect.type == EffectType.ENSURE_MIN_ORB_SLOTS:
        return replace(state, orb_slots=max(state.orb_slots, effect.amount))
    if effect.type == EffectType.GAIN_RANDOM_CURSES:
        drawn, remaining = draw_curse_keys(state.curse_deck, effect.amount)
        result = replace(state, curse_deck=remaining)
        assert result.curse_catalog is not None
        for key in drawn:
            result = obtain_card(result, result.curse_catalog[key])
        return result
    if effect.type == EffectType.GAIN_SECOND_ROTATING_CURSE_REMOVE_FIRST:
        if not state.curse_deck:
            raise ValueError("curse deck is empty")
        first = state.curse_deck[0]
        second = state.curse_deck[1] if len(state.curse_deck) > 1 else first
        rotated = state.curse_deck[2:] + (first, second) if len(state.curse_deck) > 1 else state.curse_deck
        removed_index = rotated.index(first)
        remaining = rotated[:removed_index] + rotated[removed_index + 1:]
        assert state.curse_catalog is not None
        return obtain_card(replace(state, curse_deck=remaining),
                           state.curse_catalog[second])
    if effect.type == EffectType.GAIN_ROTATING_CURSES:
        if not state.curse_deck:
            raise ValueError("curse deck is empty")
        result = state
        for _ in range(effect.amount):
            key = result.curse_deck[0]
            result = replace(result, curse_deck=result.curse_deck[1:] + (key,))
            assert result.curse_catalog is not None
            result = obtain_card(result, result.curse_catalog[key])
        return result
    if effect.type == EffectType.DRAW_ROTATING_CURSE:
        if state.pending_drawn_curse_key is not None:
            raise ValueError("resolve drawn Curse before drawing another")
        if not state.curse_deck:
            raise ValueError("curse deck is empty")
        key = state.curse_deck[0]
        return replace(state, curse_deck=state.curse_deck[1:] + (key,),
                       pending_drawn_curse_key=key)
    if effect.type == EffectType.OBTAIN_PENDING_CURSE:
        key = state.pending_drawn_curse_key
        if key is None:
            raise ValueError("no drawn Curse is pending")
        assert state.curse_catalog is not None
        return obtain_card(replace(state, pending_drawn_curse_key=None),
                           state.curse_catalog[key])
    if effect.type == EffectType.GAIN_RANDOM_NORMAL_CARDS:
        if not _has_normal_reward_capacity(state, effect.amount):
            raise ValueError("not enough cards for random normal rewards")
        result = state
        for _ in range(effect.amount):
            key, normal_deck, rare_deck = take_normal_reward_draw(
                result.normal_reward_deck, result.rare_reward_deck)
            assert result.reward_card_catalog is not None
            if key not in result.reward_card_catalog:
                raise NotImplementedError(f"normal reward has no playable definition: {key}")
            result = obtain_card(result, result.reward_card_catalog[key])
            result = replace(result, normal_reward_deck=normal_deck,
                             rare_reward_deck=rare_deck)
        return result
    if effect.type == EffectType.REVEAL_RANDOM_COLORLESS_CARDS:
        if state.neow_daily_preview_cards:
            raise ValueError("resolve existing colorless preview first")
        preview, deck = draw_colorless_offer(state.colorless_reward_deck,
                                             effect.amount)
        return replace(state, colorless_reward_deck=deck,
                       neow_daily_preview_cards=preview)
    if effect.type == EffectType.REVEAL_DUPLICATE_RANDOM_CARD:
        catalog = state.reward_card_catalog or {}
        if chance_card_key is None or chance_card_key not in catalog:
            raise ValueError("random card reveal needs a defined chance outcome")
        return replace(state, neow_daily_preview_cards=(
            state.neow_daily_preview_cards + (chance_card_key,) * effect.amount))
    if effect.type == EffectType.GAIN_DUPLICATE_RANDOM_CARD:
        catalog = state.reward_card_catalog or {}
        if chance_card_key is None or chance_card_key not in catalog:
            raise ValueError("random card gain needs a defined chance outcome")
        result = state
        for _ in range(effect.amount):
            result = obtain_card(result, catalog[chance_card_key])
        return result
    if effect.type == EffectType.GAIN_RANDOM_COLORLESS_CARDS:
        result = state
        for _ in range(effect.amount):
            drawn, deck = draw_colorless_offer(result.colorless_reward_deck, 1)
            key = drawn[0]
            catalog = result.reward_card_catalog or {}
            if key not in catalog:
                raise NotImplementedError(f"colorless reward has no playable definition: {key}")
            result = obtain_card(result, catalog[key])
            result = replace(result,
                             colorless_reward_deck=remove_colorless_reward_copy(deck, key))
        return result
    if effect.type == EffectType.GAIN_RANDOM_RARE_CARDS:
        result = state
        for _ in range(effect.amount):
            drawn, deck = draw_rare_offer(result.rare_reward_deck, 1)
            key = drawn[0]
            assert result.reward_card_catalog is not None
            if key not in result.reward_card_catalog:
                raise NotImplementedError(f"rare reward has no playable definition: {key}")
            result = obtain_card(result, result.reward_card_catalog[key])
            result = replace(result, rare_reward_deck=remove_rare_reward_copy(deck, key))
        return result
    if effect.type == EffectType.GAIN_RANDOM_RELIC_REWARDS:
        if reward_source is None or state.pending_relic_rewards:
            raise ValueError("relic reward draw requires a fresh source")
        deck = state.relic_deck
        drawn = []
        for _ in range(effect.amount):
            key, deck = draw_relic_key(deck)
            drawn.append(key)
        return replace(state, relic_deck=deck,
                       pending_relic_rewards=tuple(drawn),
                       pending_relic_reward_source=reward_source)
    if effect.type == EffectType.GAIN_RANDOM_RELIC:
        if state.pending_event_relic_key is not None or state.pending_relic_rewards:
            raise ValueError("resolve pending relic before drawing another")
        key, deck = draw_relic_key(state.relic_deck)
        return replace(state, relic_deck=deck, pending_event_relic_key=key)
    if effect.type == EffectType.GAIN_RANDOM_BOSS_RELIC:
        if state.pending_event_relic_key is not None or state.pending_relic_rewards:
            raise ValueError("resolve pending relic before drawing another")
        key, deck = draw_boss_relic_key(state.boss_relic_deck)
        return replace(state, boss_relic_deck=deck, pending_event_relic_key=key)
    if effect.type == EffectType.GAIN_SPECIFIC_RELIC:
        assert effect.relic is not None
        return equip_relic(state, effect.relic)
    if effect.type == EffectType.REMOVE_ALL_MASTER_DECK_CURSES:
        result = state
        for index in range(len(state.deck) - 1, -1, -1):
            card = result.cards[result.deck[index]]
            if (card.kind == CardKind.CURSE and card.purgeable
                    and index not in result.bottled_deck_indices):
                result = remove_deck_card(result, index)
        return result
    if effect.type == EffectType.REMOVE_FIRST_TAGGED_CARD:
        tagged = tuple(index for index, key in enumerate(state.deck)
                       if effect.required_card_tag in state.cards[key].tags)
        unupgraded = next((index for index in tagged
                           if state.cards[state.deck[index]].upgrade is not None), None)
        if unupgraded is not None:
            return remove_deck_card(state, unupgraded)
        return remove_deck_card(state, tagged[0]) if tagged else state
    if effect.type == EffectType.OFFER_RARE_CARD_CHOICE:
        if state.pending_rare_card_options:
            raise ValueError("rare card choice is already pending")
        if (state.run_mode == RunMode.DAILY
                and DailyModifier.PRISMATIC_SHARD in state.daily_modifiers):
            if effect.amount != 3:
                raise NotImplementedError(
                    "Prismatic Shard with a non-three-card rare offer is unresolved")
            result, options, sources = _draw_prismatic_rare_offer(
                state, rare_reward_sources)
            return replace(result, pending_rare_card_options=options,
                           pending_rare_card_must_choose=effect.must_choose,
                           pending_rare_card_preview_keys=_event_card_preview_keys(result, options),
                           pending_rare_card_sources=sources)
        if rare_reward_sources is not None:
            raise ValueError("rare deck selection requires a Prismatic rare reward")
        options, deck = draw_rare_offer(state.rare_reward_deck, effect.amount)
        return replace(state, rare_reward_deck=deck,
                       pending_rare_card_options=options,
                       pending_rare_card_must_choose=effect.must_choose,
                       pending_rare_card_preview_keys=_event_card_preview_keys(state, options))
    if effect.type == EffectType.OFFER_NORMAL_CARD_PACKS:
        if (state.pending_normal_card_packs or state.pending_normal_card_options
                or state.pending_event_card_options or state.pending_colorless_card_packs
                or state.pending_colorless_card_options):
            raise ValueError("normal card packs are already pending")
        replacement = None
        if (state.run_mode == RunMode.DAILY
                and DailyModifier.TRANSFORMED in state.daily_modifiers):
            replacement = DAILY_MODIFIER_DEFINITIONS[
                DailyModifier.TRANSFORMED].normal_card_reward_replacement
        if replacement is not None:
            if replacement.type != EffectType.TRANSFORM_MASTER_DECK_CARDS:
                raise NotImplementedError("unsupported normal card reward replacement")
            return replace(state, pending_transform_rewards=(
                state.pending_transform_rewards + effect.amount * replacement.amount))
        return replace(state, pending_normal_card_packs=effect.amount)
    if effect.type == EffectType.OFFER_COLORLESS_CARD_PACKS:
        if (state.pending_colorless_card_packs or state.pending_colorless_card_options
                or state.pending_normal_card_packs or state.pending_normal_card_options
                or state.pending_event_card_options):
            raise ValueError("card reward packs are already pending")
        return replace(state, pending_colorless_card_packs=effect.amount)
    if effect.type == EffectType.OFFER_NORMAL_CARD_CHOICE:
        if (state.pending_event_card_options or state.pending_normal_card_packs
                or state.pending_normal_card_options or state.pending_colorless_card_packs
                or state.pending_colorless_card_options):
            raise ValueError("normal card choice is already pending")
        source = effect.reward_character
        if source == state.character:
            source = None
        normal_pools = state.other_normal_reward_decks or {}
        rare_pools = state.other_rare_reward_decks or {}
        if source is None:
            normal, rare = state.normal_reward_deck, state.rare_reward_deck
        else:
            if source not in normal_pools or source not in rare_pools:
                raise ValueError("requested character reward deck is unavailable")
            normal, rare = normal_pools[source], rare_pools[source]
        drawn, rare_flags, normal, rare = draw_normal_offer_with_origins(
            normal, rare, effect.amount)
        origins: dict[str, bool] = {}
        for key, from_rare in zip(drawn, rare_flags, strict=True):
            origins.setdefault(key, from_rare)
        options = tuple(origins)
        if source is None:
            state = replace(state, normal_reward_deck=normal, rare_reward_deck=rare)
        else:
            state = replace(state,
                            other_normal_reward_decks={**normal_pools, source: normal},
                            other_rare_reward_decks={**rare_pools, source: rare})
        return replace(state,
                       pending_event_card_options=options,
                       pending_event_card_preview_keys=_event_card_preview_keys(state, options),
                       pending_event_card_reward_character=source,
                       pending_event_card_rare_flags=tuple(origins.values()))
    if effect.type == EffectType.GAIN_RANDOM_POTIONS:
        if (effect.skip_if_potion_obtain_prevented
                and any(relic.prevents_potion_obtain for relic in state.relics)):
            return state
        result = state
        for _ in range(effect.amount):
            key, deck = draw_potion_key(result.potion_deck)
            assert result.potion_catalog is not None
            result = replace(result, potion_deck=deck,
                             pending_potion_rewards=result.pending_potion_rewards
                             + (potion_from_draw_key(result.potion_catalog, key),))
        return result
    if effect.type == EffectType.OFFER_GOLD_REWARD:
        return replace(state, pending_gold_rewards=state.pending_gold_rewards
                       + (effect.amount,))
    if effect.type == EffectType.OFFER_MASTER_DECK_CARD_UPGRADE:
        return replace(state, pending_upgrade_rewards=state.pending_upgrade_rewards
                       + effect.amount)
    if effect.type == EffectType.UPGRADE_RANDOM_MASTER_DECK_CARDS:
        return _upgrade_random_deck_cards(state, effect.amount)
    raise NotImplementedError(f"unsupported run effect: {effect.type.name}")


def _apply_daily_modifier_trigger(state: RunState, trigger: Trigger) -> RunState:
    if state.run_mode != RunMode.DAILY:
        return state
    result = state
    for modifier in sorted(state.daily_modifiers):
        if result.player_hp <= 0:
            break
        definition = DAILY_MODIFIER_DEFINITIONS.get(modifier)
        if definition is None:
            continue
        for triggered in definition.triggered_effects:
            if triggered.trigger != trigger:
                continue
            if triggered.probability != 1.0:
                raise NotImplementedError("probabilistic daily modifiers require run RNG")
            for effect in triggered.effects:
                if effect.type == EffectType.TRANSFORM_RANDOM_MASTER_DECK_CARDS:
                    result = replace(result, pending_daily_random_transforms=(
                        result.pending_daily_random_transforms + effect.amount))
                else:
                    result = _resolve_run_effect(result, effect)
    return result


def resolve_daily_random_transform(state: RunState) -> RunState:
    """Resolve one mandatory random Transform during an end-of-combat window."""
    if (state.run_mode != RunMode.DAILY
            or state.pending_daily_random_transforms <= 0
            or state.player_hp <= 0):
        raise ValueError("no Daily random Transform is pending")
    eligible = tuple(index for index, key in enumerate(state.deck)
                     if state.cards[key].purgeable
                     and state.cards[key].kind != CardKind.CURSE)
    result = state
    if eligible:
        rng = RNG(state.daily_rng_state)
        chosen = eligible[int(rng.random() * len(eligible))]
        result = _transform_chosen_deck_cards(
            replace(state, daily_rng_state=rng.state), 1, (chosen,))
    return replace(result, pending_daily_random_transforms=(
        result.pending_daily_random_transforms - 1))


def _settle_daily_event_if_ready(state: RunState) -> RunState:
    if (state.run_mode != RunMode.DAILY
            or DailyModifier.DEADLY_EVENTS not in state.daily_modifiers):
        return state
    result = replace(state, daily_event_completion_pending=True)
    if result.pending_event_encounter is not None or _neow_has_pending_rewards(result):
        return result
    return finish_daily_event(result)


def finish_daily_event(state: RunState) -> RunState:
    """Apply a pending Daily event-end rule once its rewards are resolved."""
    if (state.current_room != RoomKind.EVENT or not state.event_resolved
            or not state.daily_event_completion_pending):
        raise ValueError("no Daily event completion is pending")
    if state.pending_event_encounter is not None or _neow_has_pending_rewards(state):
        raise ValueError("resolve Event combat and rewards before finishing the Event")
    result = _apply_daily_modifier_trigger(state, Trigger.EVENT_COMPLETED)
    return replace(result, daily_event_completion_pending=False)


def _can_remove_deck_card(state: RunState, index: int) -> bool:
    return (0 <= index < len(state.deck)
            and index not in state.bottled_deck_indices
            and state.cards[state.deck[index]].purgeable)


def remove_deck_card(state: RunState, index: int) -> RunState:
    """Remove one physical card from the master deck and resolve its loss effect."""
    if not 0 <= index < len(state.deck):
        raise IndexError("master deck index out of range")
    key = state.deck[index]
    if not _can_remove_deck_card(state, index):
        raise ValueError("chosen card cannot be removed from the master deck")
    bottled = frozenset(old - 1 if old > index else old
                        for old in state.bottled_deck_indices)
    result = replace(state, deck=state.deck[:index] + state.deck[index + 1:],
                     bottled_deck_indices=bottled)
    for effect in state.cards[key].on_master_deck_remove_effects:
        result = _resolve_run_effect(result, effect)
    return result


def shop_purge_cost(state: RunState) -> int:
    """BGShopScreen.init sets the one-card purge price by Ascension."""
    return 4 if state.ascension >= 8 else 3


def purge_at_shop(state: RunState, card_index: int) -> RunState:
    """Buy the shop's single card-removal service for this visit."""
    if state.current_room != RoomKind.SHOP and not state.shop_access:
        raise ValueError("shop purge requires a shop room")
    if state.shop_purge_used:
        raise ValueError("shop purge was already used")
    cost = shop_purge_cost(state)
    if state.gold < cost:
        raise ValueError("shop purge requires more gold")
    result = remove_deck_card(state, card_index)
    return replace(result, gold=result.gold - cost, shop_purge_used=True)


def open_shop(state: RunState) -> RunState:
    """Reveal up to three stocked cards from each of the shop's two groups."""
    if (state.current_room != RoomKind.SHOP and not state.shop_access) or state.shop_open:
        raise ValueError("shop stock requires an unopened shop room")
    if state.character is None:
        raise ValueError("shop needs a board-game character reward deck")
    colored, rare_flags, normal, rare = draw_normal_offer_with_origins(
        state.normal_reward_deck, state.rare_reward_deck, 3, allow_unfilled=True)
    colorless_deck = state.colorless_reward_deck
    colorless = ()
    if colorless_deck:
        colorless, colorless_deck = draw_colorless_offer(colorless_deck, 3)
    catalog = state.reward_card_catalog or {}
    if any(key not in catalog for key in colored + colorless):
        raise NotImplementedError("shop card stock has no playable definition")
    def card_offer(key: str, colorless: bool, from_rare: bool = False) -> ShopCardOffer:
        card = catalog[key]
        return ShopCardOffer(key, shop_card_price(card), colorless,
                             preview_card_key=_preview_obtained_card_key(state, card),
                             from_rare=from_rare)

    normal_stock = Counter(normal)
    rare_stock = Counter(rare)
    colorless_stock = Counter(colorless_deck)
    offers = []
    for key, from_rare in zip(colored, rare_flags, strict=True):
        stock = rare_stock if from_rare else normal_stock
        if stock[key]:
            offers.append(card_offer(key, False, from_rare))
            stock[key] -= 1
    for key in colorless:
        if colorless_stock[key]:
            offers.append(card_offer(key, True))
            colorless_stock[key] -= 1
    relic_deck = state.relic_deck
    relic_offers = []
    unavailable_relic_keys = {relic.key for relic in state.relics}
    relic_catalog = state.relic_catalog or {}
    for _ in range(len(relic_deck)):
        key, relic_deck = draw_relic_key(relic_deck)
        relic = relic_catalog.get(key)
        if relic is not None and relic.redraw_when_offered_for_purchase:
            relic_deck = relic_deck[:-1]
            continue
        if key in unavailable_relic_keys:
            continue
        if key not in RELIC_PRICES or relic is None:
            raise NotImplementedError(f"shop relic has no playable price or definition: {key}")
        relic_offers.append(ShopRelicOffer(key, RELIC_PRICES[key] - (not relic_offers)))
        unavailable_relic_keys.add(key)
        if len(relic_offers) == 3:
            break
    potion_deck = state.potion_deck
    potion_offers = []
    for _ in range(3):
        key, potion_deck = draw_potion_key(potion_deck)
        potion = potion_from_draw_key(state.potion_catalog or {}, key)
        if potion.key not in POTION_PRICES:
            raise NotImplementedError(f"shop potion has no source price: {potion.key}")
        potion_offers.append(ShopPotionOffer(potion.key, POTION_PRICES[potion.key]))
    return replace(state, normal_reward_deck=normal, rare_reward_deck=rare,
                   colorless_reward_deck=colorless_deck,
                   relic_deck=relic_deck, potion_deck=potion_deck,
                   shop_cards=tuple(offers), shop_relics=tuple(relic_offers),
                   shop_potions=tuple(potion_offers), shop_open=True)


def purchase_shop_card(state: RunState, offer_index: int) -> RunState:
    """Buy one visible shop card and remove its physical reward copy."""
    if not state.shop_open:
        raise ValueError("shop is not open")
    if not 0 <= offer_index < len(state.shop_cards):
        raise IndexError("shop card offer index out of range")
    offer = state.shop_cards[offer_index]
    if state.gold < offer.price:
        raise ValueError("shop card requires more gold")
    assert state.reward_card_catalog is not None
    result = obtain_card(state, state.reward_card_catalog[offer.card_key])
    normal, rare, colorless = (result.normal_reward_deck,
                               result.rare_reward_deck,
                               result.colorless_reward_deck)
    from_rare = offer.from_rare
    if from_rare is None:
        from_rare = offer.card_key not in normal
    if offer.colorless:
        colorless = remove_colorless_reward_copy(colorless, offer.card_key)
    elif from_rare:
        rare = remove_rare_reward_copy(rare, offer.card_key)
    else:
        normal = remove_normal_reward_copy(normal, offer.card_key)
    return replace(result, gold=result.gold - offer.price,
                   normal_reward_deck=normal, rare_reward_deck=rare,
                   colorless_reward_deck=colorless,
                   shop_cards=result.shop_cards[:offer_index]
                   + result.shop_cards[offer_index + 1:])


def purchase_shop_relic(state: RunState, offer_index: int, *,
                         remove_card_indices: tuple[int, ...] | None = None,
                         upgrade_card_indices: tuple[int, ...] | None = None,
                         transform_card_indices: tuple[int, ...] | None = None) -> RunState:
    """Buy a visible relic and resolve its equip effects with any supplied choices."""
    if not state.shop_open:
        raise ValueError("shop is not open")
    if not 0 <= offer_index < len(state.shop_relics):
        raise IndexError("shop relic offer index out of range")
    offer = state.shop_relics[offer_index]
    if state.gold < offer.price:
        raise ValueError("shop relic requires more gold")
    assert state.relic_catalog is not None
    result = equip_relic(replace(state, gold=state.gold - offer.price),
                         state.relic_catalog[offer.relic_key],
                         remove_card_indices=remove_card_indices,
                         upgrade_card_indices=upgrade_card_indices,
                         transform_card_indices=transform_card_indices)
    return replace(result, shop_relics=result.shop_relics[:offer_index]
                   + result.shop_relics[offer_index + 1:])


def claim_sapphire_key_from_shop(state: RunState, offer_index: int) -> RunState:
    """Discard one revealed Merchant relic to take the Sapphire Key."""
    if state.current_room != RoomKind.SHOP or not state.shop_open:
        raise ValueError("Sapphire Key Merchant choice requires an open shop")
    if ActKey.SAPPHIRE in state.act_keys:
        raise ValueError("Sapphire Key was already obtained")
    if not 0 <= offer_index < len(state.shop_relics):
        raise IndexError("shop relic offer index out of range")
    result = _resolve_run_effect(state, SAPPHIRE_KEY_EFFECT)
    return replace(result, shop_relics=result.shop_relics[:offer_index]
                   + result.shop_relics[offer_index + 1:])


def purchase_shop_potion(state: RunState, offer_index: int) -> RunState:
    if not state.shop_open:
        raise ValueError("shop is not open")
    if not 0 <= offer_index < len(state.shop_potions):
        raise IndexError("shop potion offer index out of range")
    if any(relic.prevents_potion_obtain for relic in state.relics):
        raise ValueError("owned relic prevents potion purchase")
    offer = state.shop_potions[offer_index]
    if state.gold < offer.price:
        raise ValueError("shop potion requires more gold")
    if len(state.potions) >= state.potion_capacity:
        raise ValueError("shop potion requires an open inventory slot")
    assert state.potion_catalog is not None
    result = obtain_potion(replace(state, gold=state.gold - offer.price),
                           state.potion_catalog[offer.potion_key])
    return replace(result, shop_potions=result.shop_potions[:offer_index]
                   + result.shop_potions[offer_index + 1:])


def obtain_card(state: RunState, card: CardDefinition) -> RunState:
    """Attempt to add one card to the master deck, honoring owned relic rules."""
    existing = state.cards.get(card.key)
    if existing is not None and existing != card:
        raise ValueError("card key already has a different definition")
    if any(card.kind in relic.prevent_card_obtain_kinds for relic in state.relics):
        return state
    charges = list(state.relic_charges)
    consumed_relic_index: int | None = None
    for index, relic in enumerate(state.relics):
        if (card.kind in relic.upgrade_obtained_kinds
                and card.upgrade is not None and charges[index] is not None
                and charges[index] > 0):
            card = card.upgrade
            if not (relic.free_upgrade_in_late_elite
                    and state.current_room == RoomKind.ELITE
                    and state.region >= RunRegion.CITY):
                charges[index] -= 1
                if charges[index] == 0 and relic.consumed_when_charges_deplete:
                    consumed_relic_index = index
            break
    existing = state.cards.get(card.key)
    if existing is not None and existing != card:
        raise ValueError("upgraded card key already has a different definition")
    cards = state.cards.copy()
    cards[card.key] = card
    relics = state.relics
    if consumed_relic_index is not None:
        relics = (relics[:consumed_relic_index]
                  + relics[consumed_relic_index + 1:])
        del charges[consumed_relic_index]
    return replace(state, deck=state.deck + (card.key,), cards=cards,
                   relics=relics, relic_charges=tuple(charges))


def obtain_potion(state: RunState, potion: PotionDefinition, *,
                  replace_index: int | None = None) -> RunState:
    """Gain a potion, optionally replacing one when inventory is full."""
    if any(relic.prevents_potion_obtain for relic in state.relics):
        return state
    if len(state.potions) < state.potion_capacity:
        if replace_index is not None:
            raise ValueError("replacement requires a full potion inventory")
        return replace(state, potions=state.potions + (potion,))
    if replace_index is None:
        return state
    if not 0 <= replace_index < len(state.potions):
        raise IndexError("potion index out of range")
    potions = (state.potions[:replace_index] + (potion,)
               + state.potions[replace_index + 1:])
    return replace(state, potions=potions)


def use_run_potion(state: RunState, potion_index: int) -> RunState:
    """Use an out-of-combat potion with run-supported effects."""
    if not 0 <= potion_index < len(state.potions):
        raise IndexError("potion index out of range")
    potion = state.potions[potion_index]
    if not potion.effects or any(effect.type not in
                                 (EffectType.HEAL, EffectType.GAIN_RANDOM_POTIONS)
                                 for effect in potion.effects):
        raise ValueError("potion cannot be used outside combat")
    was_full = len(state.potions) == state.potion_capacity
    result = replace(state, potions=state.potions[:potion_index]
                     + state.potions[potion_index + 1:])
    for effect in potion.effects:
        if effect.target != Target.SELF:
            raise ValueError("run potion effect must target self")
        if effect.type == EffectType.HEAL:
            result = _resolve_run_effect(result, effect)
        elif not any(relic.prevents_potion_obtain for relic in result.relics):
            for _ in range(effect.amount):
                key, deck = draw_potion_key(result.potion_deck)
                assert result.potion_catalog is not None
                drawn = potion_from_draw_key(result.potion_catalog, key)
                if was_full or len(result.potions) >= result.potion_capacity:
                    result = replace(result, potion_deck=deck,
                                     pending_potions=result.pending_potions + (drawn,))
                else:
                    result = replace(result, potion_deck=deck,
                                     potions=result.potions + (drawn,))
    return result


def discard_run_potion(state: RunState, potion_index: int) -> RunState:
    if not 0 <= potion_index < len(state.potions):
        raise IndexError("potion index out of range")
    return replace(state, potions=state.potions[:potion_index]
                   + state.potions[potion_index + 1:])


def claim_run_pending_potion(state: RunState, pending_index: int) -> RunState:
    if not 0 <= pending_index < len(state.pending_potions):
        raise IndexError("pending potion index out of range")
    if len(state.potions) >= state.potion_capacity:
        raise ValueError("open a potion slot before claiming a pending potion")
    potion = state.pending_potions[pending_index]
    return replace(state, potions=state.potions + (potion,),
                   pending_potions=state.pending_potions[:pending_index]
                   + state.pending_potions[pending_index + 1:])


def claim_potion_reward(state: RunState, reward_index: int, *,
                        replace_index: int | None = None) -> RunState:
    """Take a combat potion reward, replacing inventory if explicitly chosen."""
    if not 0 <= reward_index < len(state.pending_potion_rewards):
        raise IndexError("potion reward index out of range")
    if (len(state.potions) >= state.potion_capacity
            and replace_index is None
            and not any(relic.prevents_potion_obtain for relic in state.relics)):
        raise ValueError("choose a potion to replace or skip the reward")
    result = obtain_potion(state, state.pending_potion_rewards[reward_index],
                           replace_index=replace_index)
    return replace(result,
                   pending_potion_rewards=(result.pending_potion_rewards[:reward_index]
                                           + result.pending_potion_rewards[reward_index + 1:]))


def skip_potion_reward(state: RunState, reward_index: int) -> RunState:
    if not 0 <= reward_index < len(state.pending_potion_rewards):
        raise IndexError("potion reward index out of range")
    return replace(state, pending_potion_rewards=(state.pending_potion_rewards[:reward_index]
                                                 + state.pending_potion_rewards[reward_index + 1:]))


def _finish_relic_rewards(state: RunState) -> RunState:
    if state.pending_relic_rewards or state.pending_sapphire_key:
        return state
    source = state.pending_relic_reward_source
    result = replace(state, pending_relic_reward_source=None)
    if not isinstance(source, RelicDefinition):
        return result
    for triggered in source.triggered_effects:
        if triggered.trigger == Trigger.RELIC_REWARDS_RESOLVED:
            if triggered.probability != 1.0:
                raise NotImplementedError("probabilistic relic reward closure")
            for effect in triggered.effects:
                result = _resolve_run_effect(result, effect)
    return result


def claim_relic_reward(state: RunState, reward_index: int, *,
                       remove_card_indices: tuple[int, ...] | None = None,
                       upgrade_card_indices: tuple[int, ...] | None = None,
                       transform_card_indices: tuple[int, ...] | None = None) -> RunState:
    """Claim one offered relic, then run source effects when rewards close."""
    if not 0 <= reward_index < len(state.pending_relic_rewards):
        raise IndexError("relic reward index out of range")
    key = state.pending_relic_rewards[reward_index]
    assert state.relic_catalog is not None
    if key not in state.relic_catalog:
        raise NotImplementedError(f"relic reward has no playable definition: {key}")
    result = equip_relic(state, state.relic_catalog[key],
                         remove_card_indices=remove_card_indices,
                         upgrade_card_indices=upgrade_card_indices,
                         transform_card_indices=transform_card_indices)
    linked = result.pending_sapphire_relic_index
    key_offer = result.pending_sapphire_key
    if linked == reward_index:
        linked = None
        key_offer = False
    elif linked is not None and reward_index < linked:
        linked -= 1
    result = replace(result,
                     pending_relic_rewards=(result.pending_relic_rewards[:reward_index]
                                            + result.pending_relic_rewards[reward_index + 1:]),
                     pending_sapphire_key=key_offer,
                     pending_sapphire_relic_index=linked)
    return _finish_relic_rewards(result)


def claim_sapphire_key(state: RunState) -> RunState:
    """Take the linked key and forgo its relic reward."""
    if not state.pending_sapphire_key:
        raise ValueError("no Sapphire Key reward is available")
    linked = state.pending_sapphire_relic_index
    rewards = state.pending_relic_rewards
    if linked is not None:
        rewards = rewards[:linked] + rewards[linked + 1:]
    result = _resolve_run_effect(replace(state,
                                         pending_relic_rewards=rewards,
                                         pending_sapphire_key=False,
                                         pending_sapphire_relic_index=None),
                                 SAPPHIRE_KEY_EFFECT)
    return _finish_relic_rewards(result)


def skip_sapphire_key(state: RunState) -> RunState:
    """Decline the key without discarding the linked relic offer."""
    if not state.pending_sapphire_key:
        raise ValueError("no Sapphire Key reward is available")
    return _finish_relic_rewards(replace(state,
                                         pending_sapphire_key=False,
                                         pending_sapphire_relic_index=None))


def claim_event_relic(state: RunState, *,
                      remove_card_indices: tuple[int, ...] | None = None,
                      upgrade_card_indices: tuple[int, ...] | None = None,
                      transform_card_indices: tuple[int, ...] | None = None,
                      pay_relic_index: int | None = None) -> RunState:
    """Equip a revealed event relic before resolving its later event effects."""
    key = state.pending_event_relic_key
    if key is None:
        raise ValueError("no event relic is pending")
    assert state.relic_catalog is not None
    if key not in state.relic_catalog:
        raise NotImplementedError(f"event relic has no playable definition: {key}")
    followup = state.pending_event_relic_followup
    result = equip_relic(replace(state, pending_event_relic_key=None,
                                 pending_event_relic_followup=()),
                         state.relic_catalog[key],
                         remove_card_indices=remove_card_indices,
                         upgrade_card_indices=upgrade_card_indices,
                         transform_card_indices=transform_card_indices)
    used_payment_choice = False
    for effect in followup:
        if effect.type == EffectType.PAY_RELIC:
            if used_payment_choice:
                raise NotImplementedError("multiple event relic payments")
            if any(relic.usable_as_payment is None for relic in result.relics):
                raise NotImplementedError("event relic payment eligibility is unmapped")
            payable = tuple(index for index, relic in enumerate(result.relics)
                            if relic.usable_as_payment is True
                            and (not relic.payment_requires_charge
                                 or result.relic_charges[index] != 0))
            if payable:
                if pay_relic_index is None:
                    raise ValueError("event relic payment requires a relic choice")
                if pay_relic_index not in payable:
                    raise ValueError("relic cannot be used as event payment")
                result = pay_relic(result, pay_relic_index)
            elif pay_relic_index is not None:
                raise ValueError("no relic can be used as event payment")
            used_payment_choice = True
        else:
            result = _resolve_run_effect(result, effect)
    if pay_relic_index is not None and not used_payment_choice:
        raise ValueError("event does not request relic payment")
    return result


def claim_pending_curse(state: RunState) -> RunState:
    """Obtain a revealed Curse once preceding event rewards are resolved."""
    if state.pending_event_relic_key is not None:
        raise ValueError("resolve event relic before obtaining drawn Curse")
    if state.neow_curse_wait_for_rewards and (
            state.pending_rare_card_options or state.pending_normal_card_packs
            or state.pending_colorless_card_packs or state.pending_event_card_options
            or state.pending_potion_rewards or state.pending_relic_rewards):
        raise ValueError("resolve Neow reward before obtaining drawn Curse")
    if state.neow_curse_wait_for_rewards and state.pending_drawn_curse_key is None:
        state = _resolve_run_effect(
            state, Effect(EffectType.DRAW_ROTATING_CURSE, 1, Target.SELF))
    drawn_key = state.pending_drawn_curse_key
    result = _resolve_run_effect(
        state, Effect(EffectType.OBTAIN_PENDING_CURSE, 1, Target.SELF))
    if state.neow_curse_wait_for_rewards and drawn_key is not None:
        index = result.curse_deck.index(drawn_key)
        result = replace(result, curse_deck=result.curse_deck[:index]
                         + result.curse_deck[index + 1:])
    return replace(result, neow_curse_wait_for_rewards=False)


def skip_relic_reward(state: RunState, reward_index: int) -> RunState:
    if not 0 <= reward_index < len(state.pending_relic_rewards):
        raise IndexError("relic reward index out of range")
    linked = state.pending_sapphire_relic_index
    if linked == reward_index:
        linked = None
    elif linked is not None and reward_index < linked:
        linked -= 1
    result = replace(state,
                     pending_relic_rewards=(state.pending_relic_rewards[:reward_index]
                                            + state.pending_relic_rewards[reward_index + 1:]),
                     pending_sapphire_relic_index=linked)
    return _finish_relic_rewards(result)


def _draw_boss_relic_choices(state: RunState) -> RunState:
    """Rotate three physical boss relic previews for either chest screen."""
    deck = state.boss_relic_deck
    options: list[str] = []
    for _ in range(BOSS_RELIC_OFFER_SIZE):
        key, deck = draw_boss_relic_key(deck)
        if key not in options:
            options.append(key)
    if state.relic_catalog is None or any(
            key not in state.relic_catalog for key in options):
        raise NotImplementedError("boss relic choice has no playable definition")
    return replace(state, boss_relic_deck=deck,
                   pending_boss_relic_options=tuple(options))


def _neow_has_pending_rewards(state: RunState) -> bool:
    return bool(state.pending_potions or state.pending_potion_rewards
                or state.pending_relic_rewards or state.pending_boss_relic_options
                or state.pending_boss_card_options
                or state.pending_event_relic_key is not None
                or state.pending_drawn_curse_key is not None
                or state.neow_curse_wait_for_rewards
                or state.pending_rare_card_options or state.pending_normal_card_packs
                or state.pending_colorless_card_packs or state.pending_event_card_options
                or state.pending_gold_rewards or state.pending_upgrade_rewards
                or state.pending_transform_rewards
                or state.neow_daily_sealed_options)


def start_neow_quick_start_opening(state: RunState,
                                   target_region: RunRegion) -> RunState:
    """Grant the quick-start Gold, then queue its physical normal card packs."""
    opening = (NEOW_QUICK_START_OPENINGS.get(target_region)
               if isinstance(target_region, RunRegion) else None)
    if opening is None:
        raise ValueError("Neow quick start must target Act II, III, or IV")
    if (state.run_mode != RunMode.STANDARD
            or not state.neow_blessing_offered or state.neow_blessing_options
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None
            or state.neow_quick_start_target is not None
            or state.neow_boss_relic_stage_started):
        raise ValueError("Neow quick-start opening requires a completed blessing")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve existing rewards before Neow quick start")
    result = replace(state, neow_quick_start_target=target_region)
    for effect in opening.effects:
        result = _resolve_run_effect(result, effect)
    return result


def resolve_neow_quick_start_transform(state: RunState,
                                        card_index: int | None = None) -> RunState:
    """Transform one purgeable card, including a Curse, or skip the offer."""
    if (state.neow_quick_start_target is None
            or state.neow_quick_start_transform_resolved
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None):
        raise ValueError("Neow quick-start transform requires the card rewards")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve quick-start card rewards before transform")
    result = state
    if card_index is not None:
        effect = NEOW_QUICK_START_TRANSFORM.effect
        result = _transform_chosen_deck_cards(
            state, effect.amount, (card_index,),
            include_curses=effect.include_purgeable_curses)
    return replace(result, neow_quick_start_transform_resolved=True)


def start_neow_quick_start_die(state: RunState) -> RunState:
    """Roll the first quick-start die after the optional transform."""
    counts = {RunRegion.CITY: 1, RunRegion.BEYOND: 3,
              RunRegion.ENDING: 5}
    if (state.neow_quick_start_target not in counts
            or not state.neow_quick_start_transform_resolved
            or state.neow_die_started or state.neow_boss_relic_stage_started
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None):
        raise ValueError("Neow die requires the completed quick-start transform")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve existing rewards before Neow die")
    rng = RNG(state.monster_rng_state)
    face = int(rng.random() * 6) + 1
    return replace(state, neow_die_started=True,
                   neow_die_rounds_remaining=counts[state.neow_quick_start_target],
                   neow_die_face=face, monster_rng_state=rng.state)


def resolve_neow_quick_start_die(state: RunState,
                                 card_index: int | None = None) -> RunState:
    """Take the visible die reward; absent card choice skips optional faces."""
    face = state.neow_die_face
    if not state.neow_die_started or face is None or state.neow_die_rounds_remaining <= 0:
        raise ValueError("no Neow die face awaits resolution")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve previous Neow die reward first")
    definition = NEOW_QUICK_START_DIE_FACES[face]
    result = state
    if face in (2, 5, 6):
        if card_index is not None:
            effect = definition.effects[0]
            if face == 2:
                result = _transform_chosen_deck_cards(
                    result, 1, (card_index,),
                    include_curses=effect.include_purgeable_curses)
            elif face == 5:
                result = _upgrade_chosen_deck_cards(result, 1, (card_index,))
            else:
                result = _remove_chosen_deck_cards(result, 1, (card_index,))
        elif not definition.optional:
            result = _upgrade_chosen_deck_cards(result, 1, None)
    else:
        if card_index is not None:
            raise ValueError("this Neow die face does not select a deck card")
        for effect in definition.effects:
            result = _resolve_run_effect(result, effect)
    remaining = state.neow_die_rounds_remaining - 1
    if remaining:
        rng = RNG(result.monster_rng_state)
        next_face = int(rng.random() * 6) + 1
        return replace(result, neow_die_rounds_remaining=remaining,
                       neow_die_face=next_face, monster_rng_state=rng.state)
    return replace(result, neow_die_rounds_remaining=0, neow_die_face=None)


def offer_neow_quick_start_potion(state: RunState) -> RunState:
    """Draw the single potion reward after all quick-start die rolls."""
    if (state.neow_quick_start_target is None or not state.neow_die_started
            or state.neow_die_rounds_remaining or state.neow_die_face is not None
            or state.neow_quick_start_potion_offered
            or state.neow_boss_relic_stage_started
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None):
        raise ValueError("Neow potion requires completed quick-start die")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve die rewards before Neow potion")
    result = _resolve_run_effect(state, NEOW_QUICK_START_POTION.effect)
    return replace(result, neow_quick_start_potion_offered=True)


def start_neow_quick_start_relics(state: RunState) -> RunState:
    """Draw the first of the source's 2, 4, or 6 non-boss relics."""
    reward = NEOW_QUICK_START_RELICS.get(state.neow_quick_start_target)
    if (reward is None or not state.neow_quick_start_potion_offered
            or state.neow_quick_start_relics_started
            or state.neow_boss_relic_stage_started
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None):
        raise ValueError("Neow relics require the completed quick-start potion")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve Neow potion before relics")
    result = _resolve_run_effect(state, reward.effect)
    return replace(result, neow_quick_start_relics_started=True,
                   neow_quick_start_relics_remaining=reward.count - 1)


def next_neow_quick_start_relic(state: RunState) -> RunState:
    """Draw another relic after the prior one's acquisition resolves."""
    if (not state.neow_quick_start_relics_started
            or state.neow_quick_start_relics_remaining <= 0):
        raise ValueError("no Neow quick-start relic draw remains")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve previous Neow relic before next draw")
    reward = NEOW_QUICK_START_RELICS[state.neow_quick_start_target]
    result = _resolve_run_effect(state, reward.effect)
    return replace(result, neow_quick_start_relics_remaining=
                   state.neow_quick_start_relics_remaining - 1)


def start_neow_quick_start_rare_cards(state: RunState) -> RunState:
    """Reveal the first forced-rare three-card offer after the relics."""
    reward = NEOW_QUICK_START_RARE_CARDS.get(state.neow_quick_start_target)
    if (reward is None or not state.neow_quick_start_relics_started
            or state.neow_quick_start_relics_remaining
            or state.neow_quick_start_rare_started
            or state.neow_boss_relic_stage_started
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None):
        raise ValueError("Neow rare cards require completed quick-start relics")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve relic rewards before Neow rare cards")
    result = _resolve_run_effect(state, reward.effect)
    return replace(result, neow_quick_start_rare_started=True,
                   neow_quick_start_rare_rounds_remaining=reward.rounds - 1)


def next_neow_quick_start_rare_card_round(state: RunState) -> RunState:
    """Reveal the second rare offer after the first choice closes."""
    if (not state.neow_quick_start_rare_started
            or state.neow_quick_start_rare_rounds_remaining <= 0):
        raise ValueError("no Neow quick-start rare card round remains")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve previous Neow rare choice first")
    reward = NEOW_QUICK_START_RARE_CARDS[state.neow_quick_start_target]
    result = _resolve_run_effect(state, reward.effect)
    return replace(result, neow_quick_start_rare_rounds_remaining=
                   state.neow_quick_start_rare_rounds_remaining - 1)


def skip_neow_quick_start_rare_card_choice(state: RunState) -> RunState:
    """Close the source card reward screen without taking a rare card."""
    if not state.neow_quick_start_rare_started or not state.pending_rare_card_options:
        raise ValueError("no Neow quick-start rare choice to skip")
    return skip_rare_card_choice(state)


def start_neow_quick_start_boss_relics(state: RunState,
                                       target_region: RunRegion) -> RunState:
    """Open the quick-start boss chest stage from BGNeowQuickStart.java."""
    chest = (NEOW_QUICK_START_BOSS_CHESTS.get(target_region)
             if isinstance(target_region, RunRegion) else None)
    if chest is None:
        raise ValueError("Neow quick start must target Act II, III, or IV")
    if (state.neow_quick_start_target is not None
            and state.neow_quick_start_target != target_region):
        raise ValueError("Neow boss relics must use the selected quick-start Act")
    if (state.run_mode != RunMode.STANDARD
            or not state.neow_blessing_offered or state.neow_blessing_options
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None or state.neow_boss_relic_stage_started):
        raise ValueError("Neow boss relic stage requires a completed starting blessing")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve existing rewards before Neow boss relic stage")
    if state.neow_quick_start_target is None:
        raise ValueError("Neow boss relics require a selected quick-start Act")
    if not state.neow_quick_start_transform_resolved:
        raise ValueError("resolve quick-start transform before boss relics")
    if not state.neow_die_started or state.neow_die_rounds_remaining:
        raise ValueError("resolve quick-start die before boss relics")
    if not state.neow_quick_start_potion_offered:
        raise ValueError("offer quick-start potion before boss relics")
    if (not state.neow_quick_start_relics_started
            or state.neow_quick_start_relics_remaining):
        raise ValueError("resolve quick-start relics before boss relics")
    if (not state.neow_quick_start_rare_started
            or state.neow_quick_start_rare_rounds_remaining):
        raise ValueError("resolve quick-start rare cards before boss relics")
    return _draw_boss_relic_choices(replace(
        state, neow_boss_relic_rounds_remaining=chest.rounds,
        neow_boss_relic_stage_started=True))


def next_neow_quick_start_boss_relic_round(state: RunState) -> RunState:
    """Reveal the next round only after the previous relic's effects close."""
    if state.neow_boss_relic_rounds_remaining <= 0:
        raise ValueError("no Neow boss relic round remains")
    if (state.pending_boss_relic_options or state.pending_relic_rewards
            or state.pending_boss_card_options
            or state.pending_event_relic_key is not None
            or state.pending_drawn_curse_key is not None
            or state.neow_curse_wait_for_rewards
            or state.pending_rare_card_options or state.pending_normal_card_packs
            or state.pending_colorless_card_packs or state.pending_event_card_options
            or state.pending_potions or state.pending_potion_rewards
            or state.pending_gold_rewards
            or state.pending_upgrade_rewards):
        raise ValueError("resolve previous Neow relic reward before next round")
    return _draw_boss_relic_choices(state)


def skip_neow_quick_start_boss_relic_round(state: RunState) -> RunState:
    """Use the source screen's Skip Rewards action for one round."""
    if (state.neow_boss_relic_rounds_remaining <= 0
            or not state.pending_boss_relic_options):
        raise ValueError("no Neow boss relic choice to skip")
    return skip_boss_relic_choice(state)


def skip_boss_relic_choice(state: RunState) -> RunState:
    """Decline this boss relic reward, retaining all previews in deck order."""
    if not state.pending_boss_relic_options:
        raise ValueError("no boss relic choice to skip")
    return replace(state, pending_boss_relic_options=(),
                   neow_boss_relic_rounds_remaining=(
                       max(0, state.neow_boss_relic_rounds_remaining - 1)))


def claim_boss_relic_choice(state: RunState, option_index: int, *,
                            remove_card_indices: tuple[int, ...] | None = None,
                            upgrade_card_indices: tuple[int, ...] | None = None,
                            transform_card_indices: tuple[int, ...] | None = None) -> RunState:
    """Equip one visible boss relic; the other previews stay in the deck."""
    if not 0 <= option_index < len(state.pending_boss_relic_options):
        raise IndexError("boss relic option index out of range")
    key = state.pending_boss_relic_options[option_index]
    assert state.relic_catalog is not None
    if key not in state.relic_catalog:
        raise NotImplementedError(f"boss relic has no playable definition: {key}")
    result = equip_relic(state, state.relic_catalog[key],
                         remove_card_indices=remove_card_indices,
                         upgrade_card_indices=upgrade_card_indices,
                         transform_card_indices=transform_card_indices)
    return replace(result, pending_boss_relic_options=(),
                   neow_boss_relic_rounds_remaining=(
                       state.neow_boss_relic_rounds_remaining - 1
                       if state.neow_boss_relic_rounds_remaining else 0))


def start_neow_quick_start_later_cards(state: RunState) -> RunState:
    """Queue the post-chest normal packs, skipping their source-zero Act II row."""
    reward = NEOW_QUICK_START_LATER_CARDS.get(state.neow_quick_start_target)
    if (reward is None or not state.neow_boss_relic_stage_started
            or state.neow_boss_relic_rounds_remaining
            or state.neow_quick_start_later_cards_started
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None):
        raise ValueError("Neow later cards require the completed boss chest")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve boss relic rewards before later cards")
    result = (_resolve_run_effect(state, reward.effect)
              if reward.effect is not None else state)
    return replace(result, neow_quick_start_later_cards_started=True)


def resolve_neow_quick_start_removal(state: RunState, count: int,
                                     card_indices: tuple[int, ...] | None = None) -> RunState:
    """Take the source's zero-, one-, or two-card removal choice."""
    reward = NEOW_QUICK_START_REMOVAL.get(state.neow_quick_start_target)
    if (reward is None or not state.neow_quick_start_later_cards_started
            or state.neow_quick_start_removal_resolved
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None):
        raise ValueError("Neow removal requires completed later card packs")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve later card rewards before Neow removal")
    if type(count) is not int or count not in reward.choices:
        raise ValueError("invalid Neow quick-start removal count")
    if count == 0:
        if card_indices is not None:
            raise ValueError("skipping removal cannot select deck cards")
        result = state
    else:
        result = _remove_chosen_deck_cards(state, count, card_indices)
    return replace(result, neow_quick_start_removal_resolved=True)


def resolve_neow_quick_start_upgrades(
        state: RunState, card_indices: tuple[int, ...] | None = None) -> RunState:
    """Upgrade up to the source's 2, 4, or 6 eligible deck cards."""
    reward = NEOW_QUICK_START_UPGRADES.get(state.neow_quick_start_target)
    if (reward is None or not state.neow_quick_start_removal_resolved
            or state.neow_quick_start_upgrades_resolved
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None):
        raise ValueError("Neow upgrades require the completed removal choice")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve Neow removal rewards before upgrades")
    result = _upgrade_chosen_deck_cards(
        state, reward.effect.amount, card_indices)
    return replace(result, neow_quick_start_upgrades_resolved=True)


def enter_neow_quick_start_merchant(state: RunState) -> RunState:
    """Enter and stock the source's ShopRoom after the upgrade reward."""
    if (state.neow_quick_start_target is None
            or not state.neow_quick_start_upgrades_resolved
            or state.neow_quick_start_merchant_entered
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None):
        raise ValueError("Neow merchant requires completed quick-start upgrades")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve quick-start rewards before merchant")
    entered = replace(state, current_room=NEOW_QUICK_START_MERCHANT.room_kind,
                      shop_purge_used=False, shop_cards=(), shop_relics=(),
                      shop_potions=(), shop_open=False, shop_access=False,
                      neow_quick_start_merchant_entered=True)
    return open_shop(entered)


def leave_neow_quick_start_merchant(state: RunState) -> RunState:
    """Jump directly to the chosen Act after the quick-start ShopRoom."""
    destination = NEOW_QUICK_START_DESTINATIONS.get(state.neow_quick_start_target)
    if (destination is None or not state.neow_quick_start_merchant_entered
            or state.neow_quick_start_completed
            or state.current_room != RoomKind.SHOP or not state.shop_open
            or state.region != RunRegion.EXORDIUM):
        raise ValueError("Neow destination requires the quick-start merchant")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve merchant rewards before destination")
    result = _enter_region(state, destination.target_region)
    return replace(result, neow_quick_start_completed=True,
                   act_keys=result.act_keys | destination.granted_keys)


def claim_boss_card_choice(state: RunState, option_index: int) -> RunState:
    """Claim one boss chest card, distinct from relic-triggered rare choices."""
    if not 0 <= option_index < len(state.pending_boss_card_options):
        raise IndexError("boss card option index out of range")
    if state.pending_rare_card_options:
        raise ValueError("resolve relic rare card choice before boss card choice")
    if (state.pending_relic_rewards or state.pending_event_relic_key is not None
            or state.pending_drawn_curse_key is not None
            or state.pending_normal_card_packs or state.pending_colorless_card_packs
            or state.pending_event_card_options or state.pending_potion_rewards
            or state.pending_gold_rewards or state.pending_upgrade_rewards):
        raise ValueError("resolve pending reward before boss card choice")
    key = state.pending_boss_card_options[option_index]
    assert state.reward_card_catalog is not None
    if key not in state.reward_card_catalog:
        raise NotImplementedError(f"boss card has no playable definition: {key}")
    result = obtain_card(state, state.reward_card_catalog[key])
    if result.pending_boss_card_sources:
        source = result.pending_boss_card_sources[option_index].character
        assert source is not None
        if source == result.character:
            return replace(result,
                           rare_reward_deck=remove_rare_reward_copy(
                               result.rare_reward_deck, key),
                           pending_boss_card_options=(),
                           pending_boss_card_preview_keys=(),
                           pending_boss_card_sources=())
        assert result.other_rare_reward_decks is not None
        return replace(result, other_rare_reward_decks={
            **result.other_rare_reward_decks,
            source: remove_rare_reward_copy(
                result.other_rare_reward_decks[source], key)},
            pending_boss_card_options=(), pending_boss_card_preview_keys=(),
            pending_boss_card_sources=())
    return replace(result,
                   rare_reward_deck=remove_rare_reward_copy(result.rare_reward_deck, key),
                   pending_boss_card_options=(), pending_boss_card_preview_keys=())


def skip_boss_card_choice(state: RunState) -> RunState:
    """Decline the boss rare card reward without removing any deck copies."""
    if not state.pending_boss_card_options:
        raise ValueError("no boss card choice to skip")
    return replace(state, pending_boss_card_options=(),
                   pending_boss_card_preview_keys=(),
                   pending_boss_card_sources=())


def _draw_prismatic_rare_offer(
        state: RunState, sources: tuple[BoardGameClass, ...] | None,
        ) -> tuple[RunState, tuple[str, ...], tuple[CardRewardSource, ...]]:
    """Draw one rare card from each selected character's physical rare deck."""
    expected = DAILY_MODIFIER_DEFINITIONS[
        DailyModifier.PRISMATIC_SHARD].distinct_rare_reward_sources
    if (state.character is None or type(sources) is not tuple
            or len(sources) != expected
            or any(not isinstance(source, BoardGameClass) for source in sources)
            or len(set(sources)) != expected):
        raise ValueError("Prismatic Shard requires three distinct rare character decks")
    result = state
    options: list[str] = []
    origins: list[CardRewardSource] = []
    for source in sources:
        if source == result.character:
            drawn, deck = draw_rare_offer(result.rare_reward_deck, 1)
            result = replace(result, rare_reward_deck=deck)
        else:
            pools = result.other_rare_reward_decks or {}
            if source not in pools:
                raise ValueError("selected character rare deck is unavailable")
            drawn, deck = draw_rare_offer(pools[source], 1)
            result = replace(result, other_rare_reward_decks={**pools, source: deck})
        options.append(drawn[0])
        origins.append(CardRewardSource(source, rare=True))
    catalog = result.reward_card_catalog or {}
    if any(key not in catalog for key in options):
        raise NotImplementedError("Prismatic rare preview has no playable definition")
    return result, tuple(options), tuple(origins)


def claim_rare_card_choice(state: RunState, option_index: int) -> RunState:
    """Claim one rare preview and remove its physical copy from the deck."""
    if not 0 <= option_index < len(state.pending_rare_card_options):
        raise IndexError("rare card choice index out of range")
    key = state.pending_rare_card_options[option_index]
    assert state.reward_card_catalog is not None
    if key not in state.reward_card_catalog:
        raise NotImplementedError(f"rare reward has no playable definition: {key}")
    result = obtain_card(state, state.reward_card_catalog[key])
    if result.pending_rare_card_sources:
        source = result.pending_rare_card_sources[option_index].character
        assert source is not None
        if source == result.character:
            return replace(result, rare_reward_deck=remove_rare_reward_copy(
                result.rare_reward_deck, key), pending_rare_card_options=(),
                pending_rare_card_must_choose=False,
                pending_rare_card_preview_keys=(), pending_rare_card_sources=())
        assert result.other_rare_reward_decks is not None
        return replace(result, other_rare_reward_decks={
            **result.other_rare_reward_decks,
            source: remove_rare_reward_copy(
                result.other_rare_reward_decks[source], key)},
            pending_rare_card_options=(), pending_rare_card_must_choose=False,
            pending_rare_card_preview_keys=(),
            pending_rare_card_sources=())
    return replace(result,
                   rare_reward_deck=remove_rare_reward_copy(result.rare_reward_deck, key),
                   pending_rare_card_options=(), pending_rare_card_must_choose=False,
                   pending_rare_card_preview_keys=())


def skip_rare_card_choice(state: RunState) -> RunState:
    """Decline a revealed rare card reward, leaving physical copies in deck."""
    if not state.pending_rare_card_options:
        raise ValueError("no rare card choice to skip")
    if state.pending_rare_card_must_choose:
        raise ValueError("rare card offer requires a choice")
    return replace(state, pending_rare_card_options=(),
                   pending_rare_card_must_choose=False,
                   pending_rare_card_preview_keys=(),
                   pending_rare_card_sources=())


def open_normal_card_pack(
        state: RunState,
        sources: tuple[BoardGameClass | None, ...] | None = None) -> RunState:
    """Reveal the next pack's three physical card previews."""
    if state.pending_normal_card_packs <= 0 or state.pending_normal_card_options:
        raise ValueError("no unopened normal card pack")
    prismatic = (state.run_mode == RunMode.DAILY
                 and DailyModifier.PRISMATIC_SHARD in state.daily_modifiers)
    if prismatic:
        expected = DAILY_MODIFIER_DEFINITIONS[
            DailyModifier.PRISMATIC_SHARD].distinct_normal_reward_sources
        if (state.character is None or type(sources) is not tuple
                or len(sources) != expected
                or any(source is not None and not isinstance(source, BoardGameClass)
                       for source in sources)
                or len(set(sources)) != expected):
            raise ValueError("Prismatic Shard requires three distinct reward decks")
        result = state
        options: list[str] = []
        origins: list[CardRewardSource] = []
        for source in sources:
            if source is None:
                drawn, deck = draw_colorless_offer(result.colorless_reward_deck, 1)
                result = replace(result, colorless_reward_deck=deck)
                origins.append(CardRewardSource(None))
            else:
                own = source == result.character
                if own:
                    normal, rare = result.normal_reward_deck, result.rare_reward_deck
                else:
                    normal_pools = result.other_normal_reward_decks or {}
                    rare_pools = result.other_rare_reward_decks or {}
                    if source not in normal_pools or source not in rare_pools:
                        raise ValueError("selected character reward deck is unavailable")
                    normal, rare = normal_pools[source], rare_pools[source]
                drawn, (is_rare,), normal, rare = draw_normal_offer_with_origins(normal, rare, 1)
                if own:
                    result = replace(result, normal_reward_deck=normal,
                                     rare_reward_deck=rare)
                else:
                    result = replace(result,
                                     other_normal_reward_decks={**normal_pools, source: normal},
                                     other_rare_reward_decks={**rare_pools, source: rare})
                origins.append(CardRewardSource(source, is_rare))
            options.append(drawn[0])
        catalog = result.reward_card_catalog or {}
        if any(key not in catalog for key in options):
            raise NotImplementedError("Prismatic card preview has no playable definition")
        previews = tuple(_preview_obtained_card_key(
            state, catalog[key].upgrade
            if _elite_reward_upgrades_cards(state) and catalog[key].upgrade is not None
            else catalog[key]) for key in options)
        return replace(result, pending_normal_card_options=tuple(options),
                       pending_normal_card_preview_keys=previews,
                       pending_normal_card_sources=tuple(origins))
    if sources is not None:
        raise ValueError("reward deck selection requires Prismatic Shard")
    options, rare_flags, deck, rare_deck = draw_normal_offer_with_origins(
        state.normal_reward_deck, state.rare_reward_deck)
    catalog = state.reward_card_catalog or {}
    if any(key not in catalog for key in options):
        raise NotImplementedError("normal card preview has no playable definition")
    previews = tuple(_preview_obtained_card_key(
        state, catalog[key].upgrade
        if _elite_reward_upgrades_cards(state) and catalog[key].upgrade is not None
        else catalog[key]) for key in options)
    return replace(state, normal_reward_deck=deck, rare_reward_deck=rare_deck,
                   pending_normal_card_options=options,
                   pending_normal_card_preview_keys=previews,
                   pending_normal_card_rare_flags=rare_flags)


def offer_neow_starting_card(state: RunState) -> RunState:
    """Open Neow's guaranteed first card choice using the physical reward deck."""
    if (state.run_mode != RunMode.STANDARD
            or state.neow_starting_card_offered or state.region != RunRegion.EXORDIUM
            or state.floor_number != 1 or state.current_room is not None):
        raise ValueError("Neow's starting card can only be offered once at the start")
    if (state.pending_normal_card_packs or state.pending_normal_card_options
            or state.pending_relic_rewards or state.pending_rare_card_options
            or state.pending_potion_rewards or state.pending_gold_rewards):
        raise ValueError("resolve pending rewards before Neow's starting card")
    return open_normal_card_pack(replace(state, pending_normal_card_packs=1,
                                         neow_starting_card_offered=True))


def offer_neow_blessing(state: RunState) -> RunState:
    """Reveal one source blessing card after Neow's guaranteed card choice."""
    if (state.run_mode != RunMode.STANDARD
            or not state.neow_starting_card_offered or state.neow_blessing_offered
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None):
        raise ValueError("Neow blessing requires the completed opening card choice")
    if (state.pending_normal_card_packs or state.pending_normal_card_options
            or state.pending_rare_card_options or state.pending_colorless_card_packs
            or state.pending_potion_rewards or state.pending_relic_rewards):
        raise ValueError("resolve Neow's opening card choice first")
    options, next_rng_state = draw_neow_blessing(state.neow_rng_state)
    return replace(state, neow_blessing_options=options,
                   neow_blessing_offered=True, neow_rng_state=next_rng_state)


def start_neow_daily_blessing(state: RunState, *,
                             specialized_card_key: str | None = None,
                             sealed_rarity_rolls: tuple[CardRarity, ...] | None = None) -> RunState:
    """Open the source daily entry and resolve supported modifier rewards."""
    if (state.run_mode != RunMode.DAILY or state.neow_daily_blessing_started
            or state.neow_starting_card_offered or state.neow_blessing_offered
            or state.neow_quick_start_target is not None
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None):
        raise ValueError("daily Neow entry requires an unopened daily run")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve existing rewards before daily Neow")
    unsupported = state.daily_modifiers - {DailyModifier.HEIRLOOM,
                                           DailyModifier.ALLSTAR,
                                           DailyModifier.SHINY,
                                           DailyModifier.CURSED,
                                           DailyModifier.TERMINAL,
                                           DailyModifier.NIGHT_TERRORS,
                                           DailyModifier.DEADLY_EVENTS,
                                           DailyModifier.INSANITY,
                                           DailyModifier.TRANSFORMED,
                                           DailyModifier.VINTAGE,
                                           DailyModifier.UNCERTAIN_FUTURE,
                                           DailyModifier.PRISMATIC_SHARD,
                                           DailyModifier.SPECIALIZED,
                                           DailyModifier.SEALED_DECK}
    if unsupported:
        raise NotImplementedError("daily Neow modifier behavior is not yet modeled")
    if {DailyModifier.TRANSFORMED, DailyModifier.VINTAGE} <= state.daily_modifiers:
        raise NotImplementedError("Transformed and Vintage reward replacement conflict")
    if (DailyModifier.SPECIALIZED in state.daily_modifiers
            and specialized_card_key is None):
        raise ValueError("Specialized requires a random card chance outcome")
    if (DailyModifier.SPECIALIZED not in state.daily_modifiers
            and specialized_card_key is not None):
        raise ValueError("random card outcome requires Specialized")
    if (DailyModifier.SEALED_DECK in state.daily_modifiers) != (sealed_rarity_rolls is not None):
        raise ValueError("Sealed Deck requires explicit rarity chance outcomes")
    result = state
    for modifier in sorted(state.daily_modifiers):
        definition = DAILY_MODIFIER_DEFINITIONS.get(modifier)
        if definition is not None:
            for effect in definition.starting_effects:
                result = _resolve_run_effect(result, effect)
    if DailyModifier.HEIRLOOM in state.daily_modifiers:
        for effect in NEOW_DAILY_HEIRLOOM.effects:
            result = _resolve_run_effect(result, effect)
    if DailyModifier.ALLSTAR in state.daily_modifiers:
        for effect in NEOW_DAILY_ALLSTAR.effects:
            result = _resolve_run_effect(result, effect)
    if DailyModifier.SHINY in state.daily_modifiers:
        for effect in NEOW_DAILY_SHINY.effects:
            result = _resolve_run_effect(result, effect)
    if DailyModifier.CURSED in state.daily_modifiers:
        for effect in NEOW_DAILY_CURSED.effects:
            result = _resolve_run_effect(result, effect)
    if DailyModifier.SPECIALIZED in state.daily_modifiers:
        specialized = (NEOW_DAILY_SPECIALIZED_WITH_SEALED
                       if DailyModifier.SEALED_DECK in state.daily_modifiers
                       else NEOW_DAILY_SPECIALIZED)
        for effect in specialized.effects:
            result = _resolve_run_effect(result, effect,
                                         chance_card_key=specialized_card_key)
    if DailyModifier.SEALED_DECK in state.daily_modifiers:
        normal_deck = result.normal_reward_deck
        rare_deck = result.rare_reward_deck
        options: list[str] = []
        for rarity in sealed_rarity_rolls or ():
            if len(options) == NEOW_DAILY_SEALED_DECK.offer_count:
                break
            if rarity in (CardRarity.COMMON, CardRarity.UNCOMMON):
                offer, normal_deck, rare_deck = draw_normal_offer(
                    normal_deck, rare_deck, 1)
            elif rarity == CardRarity.RARE:
                offer, rare_deck = draw_rare_offer(rare_deck, 1)
            else:
                raise ValueError("Sealed Deck rarity outcome must be common, uncommon, or rare")
            if offer[0] not in options:
                options.append(offer[0])
        if len(options) != NEOW_DAILY_SEALED_DECK.offer_count:
            raise ValueError("Sealed Deck outcomes did not produce 30 unique cards")
        if (result.reward_card_catalog is None or any(
                key not in result.reward_card_catalog for key in options)):
            raise NotImplementedError("Sealed Deck offer lacks playable card definitions")
        result = replace(result, normal_reward_deck=normal_deck,
                         rare_reward_deck=rare_deck,
                         neow_daily_sealed_options=tuple(options))
    return replace(result, neow_daily_blessing_started=True,
                   neow_daily_blessing_resolved=not state.daily_modifiers)


def choose_neow_daily_sealed_cards(state: RunState,
                                   indices: tuple[int, ...]) -> RunState:
    """Acquire ten distinct cards from Sealed Deck's displayed offer."""
    options = state.neow_daily_sealed_options
    if not state.neow_daily_blessing_started or len(options) != 30:
        raise ValueError("no Sealed Deck choice is pending")
    if (len(indices) != NEOW_DAILY_SEALED_DECK.choose_count
            or len(set(indices)) != len(indices)
            or any(type(index) is not int or not 0 <= index < len(options)
                   for index in indices)):
        raise ValueError("choose ten distinct Sealed Deck card indices")
    assert state.reward_card_catalog is not None
    result = replace(state, neow_daily_sealed_options=())
    for index in indices:
        result = obtain_card(result, state.reward_card_catalog[options[index]])
    return result


def finish_neow_daily_blessing(state: RunState) -> RunState:
    """Close a daily modifier reward after its acquisition resolves."""
    if (state.run_mode != RunMode.DAILY
            or not state.neow_daily_blessing_started
            or state.neow_daily_blessing_resolved):
        raise ValueError("no daily Neow reward awaits completion")
    if _neow_has_pending_rewards(state):
        raise ValueError("resolve daily Neow rewards first")
    return replace(state, neow_daily_blessing_resolved=True,
                   neow_daily_preview_cards=())


def choose_neow_blessing(state: RunState, option_index: int, *,
                         card_indices: tuple[int, ...] | None = None) -> RunState:
    """Resolve an option through the same run mechanics used by other rewards."""
    if (state.run_mode != RunMode.STANDARD
            or not state.neow_blessing_offered
            or state.region != RunRegion.EXORDIUM or state.floor_number != 1
            or state.current_room is not None
            or not state.neow_blessing_options):
        raise ValueError("no active Neow blessing choice")
    if not 0 <= option_index < len(state.neow_blessing_options):
        raise IndexError("Neow blessing option index out of range")
    option = state.neow_blessing_options[option_index]
    result = state
    if option.drawback is not None and option.drawback.type != EffectType.DRAW_ROTATING_CURSE:
        result = _resolve_run_effect(result, option.drawback)
    for effect in option.rewards:
        if effect.type == EffectType.REMOVE_MASTER_DECK_CARDS:
            result = _remove_chosen_deck_cards(result, effect.amount, card_indices)
        elif effect.type == EffectType.TRANSFORM_MASTER_DECK_CARDS:
            result = _transform_chosen_deck_cards(
                result, effect.amount, card_indices,
                include_curses=effect.include_purgeable_curses)
        elif effect.type == EffectType.UPGRADE_MASTER_DECK_CARDS:
            result = _upgrade_chosen_deck_cards(result, effect.amount, card_indices)
        else:
            if card_indices is not None:
                raise ValueError("this Neow reward does not choose master-deck cards")
            result = _resolve_run_effect(result, effect)
    if option.drawback is not None and option.drawback.type == EffectType.DRAW_ROTATING_CURSE:
        result = replace(result, neow_curse_wait_for_rewards=True)
    return replace(result, neow_blessing_options=())


def open_colorless_card_pack(state: RunState) -> RunState:
    """Reveal the next three rotating colorless reward cards."""
    if state.pending_colorless_card_packs <= 0 or state.pending_colorless_card_options:
        raise ValueError("no unopened colorless card pack")
    options, deck = draw_colorless_offer(state.colorless_reward_deck)
    return replace(state, colorless_reward_deck=deck,
                   pending_colorless_card_options=options)


def claim_colorless_card_choice(state: RunState, option_index: int) -> RunState:
    if not 0 <= option_index < len(state.pending_colorless_card_options):
        raise IndexError("colorless card option index out of range")
    key = state.pending_colorless_card_options[option_index]
    assert state.reward_card_catalog is not None
    if key not in state.reward_card_catalog:
        raise NotImplementedError(f"colorless reward has no playable definition: {key}")
    result = obtain_card(state, state.reward_card_catalog[key])
    return replace(result,
                   colorless_reward_deck=remove_colorless_reward_copy(
                       result.colorless_reward_deck, key),
                   pending_colorless_card_options=(),
                   pending_colorless_card_packs=result.pending_colorless_card_packs - 1)


def skip_colorless_card_pack(state: RunState) -> RunState:
    if not state.pending_colorless_card_options:
        raise ValueError("no colorless card choice to skip")
    return replace(state, pending_colorless_card_options=(),
                   pending_colorless_card_packs=state.pending_colorless_card_packs - 1)


def claim_normal_card_choice(state: RunState, option_index: int) -> RunState:
    """Claim one preview; acquiring removes up to two physical copies."""
    if not 0 <= option_index < len(state.pending_normal_card_options):
        raise IndexError("normal card option index out of range")
    key = state.pending_normal_card_options[option_index]
    assert state.reward_card_catalog is not None
    if key not in state.reward_card_catalog:
        raise NotImplementedError(f"card reward has no playable definition: {key}")
    card = state.reward_card_catalog[key]
    if _elite_reward_upgrades_cards(state) and card.upgrade is not None:
        card = card.upgrade
    result = obtain_card(state, card)
    if result.pending_normal_card_sources:
        origin = result.pending_normal_card_sources[option_index]
        if origin.character is None:
            return replace(result,
                           colorless_reward_deck=remove_colorless_reward_copy(
                               result.colorless_reward_deck, key),
                           pending_normal_card_options=(),
                           pending_normal_card_preview_keys=(),
                           pending_normal_card_sources=(),
                           pending_normal_card_packs=result.pending_normal_card_packs - 1)
        own = origin.character == result.character
        if own:
            normal_deck, rare_deck = result.normal_reward_deck, result.rare_reward_deck
        else:
            assert result.other_normal_reward_decks is not None
            assert result.other_rare_reward_decks is not None
            normal_deck = result.other_normal_reward_decks[origin.character]
            rare_deck = result.other_rare_reward_decks[origin.character]
        if origin.rare:
            rare_deck = remove_rare_reward_copy(rare_deck, key)
        else:
            for _ in range(2):
                if key in normal_deck:
                    normal_deck = remove_normal_reward_copy(normal_deck, key)
        changes = ({"normal_reward_deck": normal_deck,
                    "rare_reward_deck": rare_deck} if own else {
                    "other_normal_reward_decks": {
                        **result.other_normal_reward_decks, origin.character: normal_deck},
                    "other_rare_reward_decks": {
                        **result.other_rare_reward_decks, origin.character: rare_deck}})
        return replace(result, **changes, pending_normal_card_options=(),
                       pending_normal_card_preview_keys=(),
                       pending_normal_card_sources=(),
                       pending_normal_card_packs=result.pending_normal_card_packs - 1)
    normal_deck, rare_deck = result.normal_reward_deck, result.rare_reward_deck
    # Older pending offers lack draw origins. Prefer the normal deck if present.
    from_rare = (result.pending_normal_card_rare_flags[option_index]
                 if result.pending_normal_card_rare_flags else key not in normal_deck)
    if from_rare:
        rare_deck = remove_rare_reward_copy(rare_deck, key)
    else:
        for _ in range(min(2, normal_deck.count(key))):
            normal_deck = remove_normal_reward_copy(normal_deck, key)
    return replace(result, normal_reward_deck=normal_deck,
                   rare_reward_deck=rare_deck,
                   pending_normal_card_options=(),
                   pending_normal_card_preview_keys=(),
                   pending_normal_card_rare_flags=(),
                   pending_normal_card_packs=result.pending_normal_card_packs - 1)


def claim_event_card_choice(state: RunState, option_index: int) -> RunState:
    """Claim one event preview and remove its single physical reward copy."""
    if not 0 <= option_index < len(state.pending_event_card_options):
        raise IndexError("event card option index out of range")
    key = state.pending_event_card_options[option_index]
    assert state.reward_card_catalog is not None
    if key not in state.reward_card_catalog:
        raise NotImplementedError(f"event card reward has no playable definition: {key}")
    result = obtain_card(state, state.reward_card_catalog[key])
    source = result.pending_event_card_reward_character
    if source is None:
        normal_deck, rare_deck = result.normal_reward_deck, result.rare_reward_deck
    else:
        assert result.other_normal_reward_decks is not None
        assert result.other_rare_reward_decks is not None
        normal_deck = result.other_normal_reward_decks[source]
        rare_deck = result.other_rare_reward_decks[source]
    rare_flags = result.pending_event_card_rare_flags
    from_rare = rare_flags[option_index] if rare_flags else key not in normal_deck
    if from_rare and key in rare_deck:
        rare_deck = remove_rare_reward_copy(rare_deck, key)
    elif not from_rare and key in normal_deck:
        normal_deck = remove_normal_reward_copy(normal_deck, key)
    else:
        raise ValueError("chosen event card is missing from its source reward deck")
    if source is None:
        return replace(result, normal_reward_deck=normal_deck,
                       rare_reward_deck=rare_deck, pending_event_card_options=(),
                       pending_event_card_preview_keys=(),
                       pending_event_card_rare_flags=(),
                       pending_event_card_reward_character=None)
    return replace(result,
                   other_normal_reward_decks={**result.other_normal_reward_decks,
                                              source: normal_deck},
                   other_rare_reward_decks={**result.other_rare_reward_decks,
                                            source: rare_deck},
                   pending_event_card_options=(),
                   pending_event_card_preview_keys=(),
                   pending_event_card_rare_flags=(),
                   pending_event_card_reward_character=None)


def skip_event_card_choice(state: RunState) -> RunState:
    """Decline a revealed event card choice without consuming a reward copy."""
    if not state.pending_event_card_options:
        raise ValueError("no event card choice to skip")
    return replace(state, pending_event_card_options=(),
                   pending_event_card_preview_keys=(),
                   pending_event_card_rare_flags=(),
                   pending_event_card_reward_character=None)


def skip_normal_card_pack(state: RunState) -> RunState:
    """Close an opened pack, or skip an unopened one, without taking a card."""
    if state.pending_normal_card_packs <= 0:
        raise ValueError("no normal card pack to skip")
    return replace(state, pending_normal_card_options=(),
                   pending_normal_card_preview_keys=(),
                   pending_normal_card_sources=(),
                   pending_normal_card_rare_flags=(),
                   pending_normal_card_packs=state.pending_normal_card_packs - 1)


def claim_transform_reward(state: RunState, card_index: int) -> RunState:
    """Use one Transformed card-reward icon on a chosen non-Curse deck card."""
    if state.pending_transform_rewards <= 0:
        raise ValueError("no Transform reward is pending")
    result = _transform_chosen_deck_cards(state, 1, (card_index,))
    return replace(result, pending_transform_rewards=(
        result.pending_transform_rewards - 1))


def skip_transform_reward(state: RunState) -> RunState:
    """Decline one Transformed card reward under the general skip rule."""
    if state.pending_transform_rewards <= 0:
        raise ValueError("no Transform reward is pending")
    return replace(state, pending_transform_rewards=state.pending_transform_rewards - 1)


def claim_gold_reward(state: RunState, reward_index: int = 0) -> RunState:
    if not 0 <= reward_index < len(state.pending_gold_rewards):
        raise IndexError("gold reward index out of range")
    amount = state.pending_gold_rewards[reward_index]
    result = _resolve_run_effect(state, Effect(EffectType.GAIN_GOLD, amount, Target.SELF))
    return replace(result, pending_gold_rewards=(
        result.pending_gold_rewards[:reward_index]
        + result.pending_gold_rewards[reward_index + 1:]))


def skip_gold_reward(state: RunState, reward_index: int = 0) -> RunState:
    if not 0 <= reward_index < len(state.pending_gold_rewards):
        raise IndexError("gold reward index out of range")
    return replace(state, pending_gold_rewards=(
        state.pending_gold_rewards[:reward_index]
        + state.pending_gold_rewards[reward_index + 1:]))


def claim_upgrade_reward(state: RunState, card_index: int) -> RunState:
    if state.pending_upgrade_rewards <= 0:
        raise ValueError("no card upgrade reward is pending")
    result = _upgrade_chosen_deck_cards(state, 1, (card_index,))
    return replace(result, pending_upgrade_rewards=result.pending_upgrade_rewards - 1)


def skip_upgrade_reward(state: RunState) -> RunState:
    if state.pending_upgrade_rewards <= 0:
        raise ValueError("no card upgrade reward is pending")
    return replace(state, pending_upgrade_rewards=state.pending_upgrade_rewards - 1)


def _eligible_removal_indices(state: RunState,
                              allowed_rarities: tuple[CardRarity, ...] = ()) -> tuple[int, ...]:
    return tuple(index for index, key in enumerate(state.deck)
                 if _can_remove_deck_card(state, index)
                 and (not allowed_rarities or state.cards[key].rarity in allowed_rarities))


def _remove_chosen_deck_cards(state: RunState, count: int,
                              indices: tuple[int, ...] | None,
                              allowed_rarities: tuple[CardRarity, ...] = ()) -> RunState:
    eligible = _eligible_removal_indices(state, allowed_rarities)
    if allowed_rarities and len(eligible) < count:
        raise ValueError("not enough cards of an allowed rarity to remove")
    remove_count = min(count, len(eligible))
    if len(eligible) <= count:
        chosen = eligible
        if indices is not None and tuple(sorted(indices)) != chosen:
            raise ValueError("all remaining purgeable cards must be removed")
    else:
        if indices is None or len(indices) != remove_count:
            raise ValueError("choose the required number of cards to remove")
        chosen = indices
    if (len(set(chosen)) != len(chosen)
            or any(index not in eligible for index in chosen)):
        raise ValueError("card removal choices must be distinct purgeable deck indices")
    result = state
    removed_original_indices: list[int] = []
    for index in chosen:
        adjusted = index - sum(previous < index for previous in removed_original_indices)
        result = remove_deck_card(result, adjusted)
        removed_original_indices.append(index)
    return result


def _eligible_transform_indices(state: RunState, *, include_curses: bool = False) -> tuple[int, ...]:
    return tuple(index for index in _eligible_removal_indices(state)
                 if include_curses or state.cards[state.deck[index]].kind != CardKind.CURSE)


def _transform_replacement_error(state: RunState, count: int) -> str | None:
    if not count:
        return None
    if not state.normal_reward_deck:
        return "transform replacement deck is empty"
    if not _has_normal_reward_capacity(state, count):
        return "not enough transform replacements"
    return None


def _transform_chosen_deck_cards(state: RunState, count: int,
                                 indices: tuple[int, ...] | None, *,
                                 include_curses: bool = False) -> RunState:
    eligible = _eligible_transform_indices(state, include_curses=include_curses)
    transform_count = min(count, len(eligible))
    replacement_error = _transform_replacement_error(state, transform_count)
    if replacement_error is not None:
        raise ValueError(replacement_error)
    if len(eligible) <= count:
        chosen = eligible
        if indices is not None and tuple(sorted(indices)) != chosen:
            raise ValueError("all remaining transformable cards must be transformed")
    else:
        if indices is None or len(indices) != transform_count:
            raise ValueError("choose the required number of cards to transform")
        chosen = indices
    if (len(set(chosen)) != len(chosen)
            or any(index not in eligible for index in chosen)):
        eligible_name = "eligible" if include_curses else "non-Curse"
        raise ValueError(f"transform choices must be distinct {eligible_name} deck indices")
    result = state
    removed_original_indices: list[int] = []
    for index in chosen:
        adjusted = index - sum(previous < index for previous in removed_original_indices)
        result = remove_deck_card(result, adjusted)
        removed_original_indices.append(index)
        key, normal_deck, rare_deck = take_normal_reward_draw(
            result.normal_reward_deck, result.rare_reward_deck)
        assert result.reward_card_catalog is not None
        if key not in result.reward_card_catalog:
            raise NotImplementedError(f"transformed card has no playable definition: {key}")
        result = obtain_card(result, result.reward_card_catalog[key])
        result = replace(result, normal_reward_deck=normal_deck,
                         rare_reward_deck=rare_deck)
    return result


def _eligible_upgrade_indices(state: RunState, card_kind: CardKind | None = None,
                              card_tag: CardTag | None = None) -> tuple[int, ...]:
    return tuple(index for index, key in enumerate(state.deck)
                 if state.cards[key].upgrade is not None
                 and (card_kind is None or state.cards[key].kind == card_kind)
                 and (card_tag is None or card_tag in state.cards[key].tags))


def _upgrade_chosen_deck_cards(state: RunState, count: int,
                               indices: tuple[int, ...] | None, *,
                               card_kind: CardKind | None = None,
                               card_tag: CardTag | None = None,
                               choose_first: bool = False) -> RunState:
    eligible = _eligible_upgrade_indices(state, card_kind, card_tag)
    upgrade_count = min(count, len(eligible))
    if choose_first:
        if indices is not None:
            raise ValueError("first eligible upgrade does not take a choice")
        chosen = eligible[:upgrade_count]
    elif len(eligible) <= count:
        chosen = eligible
        if indices is not None and tuple(sorted(indices)) != chosen:
            raise ValueError("all remaining upgradable cards must be upgraded")
    else:
        if indices is None or len(indices) != upgrade_count:
            raise ValueError("choose the required number of cards to upgrade")
        chosen = indices
    if (len(set(chosen)) != len(chosen)
            or any(index not in eligible for index in chosen)):
        raise ValueError("upgrade choices must be distinct upgradable deck indices")
    cards = state.cards.copy()
    deck = list(state.deck)
    for index in chosen:
        upgraded = state.cards[state.deck[index]].upgrade
        assert upgraded is not None
        existing = cards.get(upgraded.key)
        if existing is not None and existing != upgraded:
            raise ValueError("upgraded card key already has a different definition")
        cards[upgraded.key] = upgraded
        deck[index] = upgraded.key
    return replace(state, cards=cards, deck=tuple(deck))


def _upgrade_random_deck_cards(state: RunState, count: int) -> RunState:
    """Choose physical upgradable copies with an explicit run RNG draw."""
    rng = RNG(state.event_rng_state)
    rng.random()  # Source seeds a local shuffle with one draw from miscRng.
    shuffle_rng = RNG(rng.state)
    eligible = [index for index, key in enumerate(state.deck)
                if state.cards[key].upgrade is not None]
    shuffle_rng.shuffle(eligible)
    result = _upgrade_chosen_deck_cards(state, count,
                                        tuple(eligible[:count]))
    return replace(result, event_rng_state=rng.state)


def activate_run_relic(state: RunState, relic_index: int, *,
                       upgrade_card_indices: tuple[int, ...] | None = None) -> RunState:
    """Resolve an out-of-combat relic activation and its ordered effects."""
    if state.active_event is not None and state.active_event.locks_relic_activation:
        raise ValueError("active event locks relic activation")
    if not 0 <= relic_index < len(state.relics):
        raise IndexError("relic index out of range")
    if (state.pending_potions or state.pending_potion_rewards
            or state.pending_relic_rewards or state.pending_event_relic_key is not None
            or state.pending_drawn_curse_key is not None
            or state.pending_normal_card_packs
            or state.pending_colorless_card_packs
            or state.pending_colorless_card_options
            or state.pending_event_card_options
            or state.pending_gold_rewards or state.pending_upgrade_rewards):
        raise ValueError("resolve pending rewards before activating a relic")
    relic = state.relics[relic_index]
    if not relic.run_active_effects:
        raise ValueError("relic has no run activation")
    result = state
    used_upgrade_choice = False
    for effect in relic.run_active_effects:
        if _effect_excludes_run_character(result, effect):
            continue
        if effect.type == EffectType.UPGRADE_FIRST_MASTER_DECK_CARD:
            result = _upgrade_chosen_deck_cards(result, effect.amount, None,
                                                 card_tag=effect.required_card_tag,
                                                 choose_first=True)
        elif effect.type == EffectType.UPGRADE_MASTER_DECK_CARDS:
            if used_upgrade_choice:
                raise NotImplementedError("multiple run relic upgrade choices")
            result = _upgrade_chosen_deck_cards(result, effect.amount,
                                                 upgrade_card_indices,
                                                 card_kind=effect.required_card_kind)
            used_upgrade_choice = True
        else:
            result = _resolve_run_effect(result, effect)
    if upgrade_card_indices is not None and not used_upgrade_choice:
        raise ValueError("relic does not offer deck upgrades")
    if relic.consumed_on_run_activation:
        result = replace(result,
                         relics=result.relics[:relic_index] + result.relics[relic_index + 1:],
                         relic_charges=(result.relic_charges[:relic_index]
                                        + result.relic_charges[relic_index + 1:]))
    return result


def equip_relic(state: RunState, relic: RelicDefinition, *,
                remove_card_indices: tuple[int, ...] | None = None,
                upgrade_card_indices: tuple[int, ...] | None = None,
                transform_card_indices: tuple[int, ...] | None = None) -> RunState:
    if state.pending_rare_card_options:
        raise ValueError("resolve rare card choice before equipping another relic")
    if state.pending_normal_card_packs:
        raise ValueError("resolve normal card packs before equipping another relic")
    if state.pending_colorless_card_packs or state.pending_colorless_card_options:
        raise ValueError("resolve colorless card packs before equipping another relic")
    if state.pending_event_relic_key is not None:
        raise ValueError("resolve event relic before equipping another relic")
    if state.pending_event_card_options:
        raise ValueError("resolve event card choice before equipping another relic")
    if any(owned.key == relic.key for owned in state.relics):
        raise ValueError("relic is already equipped")
    assert state.relic_catalog is not None
    existing = state.relic_catalog.get(relic.key)
    if existing is not None and existing != relic:
        raise ValueError("relic key already has a different definition")
    catalog = state.relic_catalog.copy()
    catalog[relic.key] = relic
    result = replace(state, relics=state.relics + (relic,),
                     relic_charges=state.relic_charges + (relic.initial_charges,),
                     relic_catalog=catalog)
    used_removal_choice = False
    used_upgrade_choice = False
    used_transform_choice = False
    for triggered in relic.triggered_effects:
        if triggered.trigger == Trigger.EQUIP:
            if triggered.probability != 1.0:
                raise NotImplementedError("probabilistic equip effect requires run RNG")
            for effect in triggered.effects:
                if _effect_excludes_run_character(result, effect):
                    continue
                if effect.type == EffectType.REMOVE_MASTER_DECK_CARDS:
                    if used_removal_choice:
                        raise NotImplementedError("multiple equip removal choices")
                    result = _remove_chosen_deck_cards(result, effect.amount,
                                                        remove_card_indices,
                                                        effect.allowed_card_rarities)
                    used_removal_choice = True
                elif effect.type == EffectType.UPGRADE_MASTER_DECK_CARDS:
                    if used_upgrade_choice:
                        raise NotImplementedError("multiple equip upgrade choices")
                    result = _upgrade_chosen_deck_cards(result, effect.amount,
                                                         upgrade_card_indices,
                                                         card_kind=effect.required_card_kind)
                    used_upgrade_choice = True
                elif effect.type == EffectType.TRANSFORM_MASTER_DECK_CARDS:
                    if used_transform_choice:
                        raise NotImplementedError("multiple equip transform choices")
                    result = _transform_chosen_deck_cards(
                        result, effect.amount, transform_card_indices,
                        include_curses=effect.include_purgeable_curses)
                    used_transform_choice = True
                else:
                    result = _resolve_run_effect(result, effect, reward_source=relic)
    if remove_card_indices is not None and not used_removal_choice:
        raise ValueError("relic does not offer deck removal")
    if upgrade_card_indices is not None and not used_upgrade_choice:
        raise ValueError("relic does not offer deck upgrades")
    if transform_card_indices is not None and not used_transform_choice:
        raise ValueError("relic does not offer deck transforms")
    # The pinned mod rotates draws and notes that obtained physical relics
    # should be removed from these decks.
    if relic.key in result.relic_deck:
        result = replace(result, relic_deck=remove_relic_copy(
            result.relic_deck, relic.key))
    if relic.key in result.boss_relic_deck:
        result = replace(result, boss_relic_deck=remove_relic_copy(
            result.boss_relic_deck, relic.key))
    if relic.consumed_on_equip:
        result = replace(result, relics=result.relics[:-1],
                         relic_charges=result.relic_charges[:-1])
    return result


def pay_relic(state: RunState, index: int) -> RunState:
    """Surrender one source-eligible relic for an event payment."""
    if not 0 <= index < len(state.relics):
        raise IndexError("relic index out of range")
    relic = state.relics[index]
    if relic.usable_as_payment is None:
        raise NotImplementedError("relic payment eligibility has not been mapped")
    if not relic.usable_as_payment:
        raise ValueError("relic cannot be used as payment")
    if relic.payment_requires_charge and state.relic_charges[index] == 0:
        raise ValueError("spent relic cannot be used as payment")
    return replace(state, relics=state.relics[:index] + state.relics[index + 1:],
                   relic_charges=(state.relic_charges[:index]
                                  + state.relic_charges[index + 1:]))


def _payable_relic_count(state: RunState) -> int:
    if any(relic.usable_as_payment is None for relic in state.relics):
        raise NotImplementedError("relic payment eligibility is unmapped")
    return sum(relic.usable_as_payment
               and (not relic.payment_requires_charge
                    or state.relic_charges[index] != 0)
               for index, relic in enumerate(state.relics))


def advance_region(state: RunState, region: RunRegion) -> RunState:
    if state.player_hp <= 0:
        raise ValueError("a defeated player cannot advance")
    if state.daily_event_completion_pending:
        raise ValueError("finish Daily Event before advancing")
    if state.pending_daily_random_transforms:
        raise ValueError("resolve Daily random Transform before advancing")
    if state.pending_transform_rewards:
        raise ValueError("resolve Transform rewards before advancing")
    if (state.region == ASCENSION_DOUBLE_BOSS.region
            and state.ascension >= ASCENSION_DOUBLE_BOSS.minimum_ascension
            and 0 < state.bosses_defeated_in_region
            < ASCENSION_DOUBLE_BOSS.bosses_required):
        raise ValueError("defeat the second Act III boss before advancing")
    if (state.run_mode == RunMode.DAILY
            and not state.neow_daily_blessing_resolved):
        raise ValueError("resolve daily Neow before advancing")
    if (state.neow_quick_start_target is not None
            and state.region == RunRegion.EXORDIUM):
        raise ValueError("finish Neow quick start through its merchant")
    if state.neow_boss_relic_rounds_remaining:
        raise ValueError("finish Neow boss relic rounds before advancing")
    if state.pending_event_encounter is not None:
        raise ValueError("finish event encounter before advancing")
    if state.pending_potion_rewards:
        raise ValueError("resolve potion rewards before advancing")
    if state.pending_relic_rewards:
        raise ValueError("resolve relic rewards before advancing")
    if state.pending_sapphire_key:
        raise ValueError("resolve Sapphire Key choice before advancing")
    if state.pending_boss_relic_options:
        raise ValueError("resolve boss relic choice before advancing")
    if state.pending_boss_card_options:
        raise ValueError("resolve boss card choice before advancing")
    if state.pending_event_relic_key is not None:
        raise ValueError("resolve event relic before advancing")
    if state.pending_drawn_curse_key is not None:
        raise ValueError("resolve drawn Curse before advancing")
    if state.pending_rare_card_options:
        raise ValueError("resolve rare card choice before advancing")
    if state.pending_normal_card_packs:
        raise ValueError("resolve normal card packs before advancing")
    if state.pending_colorless_card_packs or state.pending_colorless_card_options:
        raise ValueError("resolve colorless card packs before advancing")
    if state.pending_event_card_options:
        raise ValueError("resolve event card choice before advancing")
    if state.pending_gold_rewards or state.pending_upgrade_rewards:
        raise ValueError("resolve remaining rewards before advancing")
    if not isinstance(region, RunRegion) or region.value != state.region.value + 1:
        raise ValueError("run must advance to the next region")
    if (region == ACT_FOUR_GATE.destination
            and not ACT_FOUR_GATE.required_keys <= state.act_keys):
        raise ValueError("entering Act IV requires all three Act keys")
    return _enter_region(state, region)


def _enter_region(state: RunState, region: RunRegion) -> RunState:
    """Refresh the destination's physical decks and room state."""
    rng = RNG(state.encounter_rng_state)
    monster_rng = RNG(state.monster_rng_state)
    reward_rng = RNG(state.normal_reward_rng_state)
    event_deck_rng = RNG(state.event_deck_rng_state)
    event_deck = (shuffled_event_deck(
        region, state.ascension, event_deck_rng,
        colorless_unlocked=state.colorless_events_unlocked)
        if state.event_deck_auto_refresh else state.event_deck)
    if (state.event_deck_auto_refresh and state.event_catalog is not None
            and any(key not in state.event_catalog for key in event_deck)):
        raise ValueError("destination Event deck needs defined Event cards")
    normal_reward_deck = state.normal_reward_deck
    if region in ACT_CARD_REWARD_SHUFFLE.destinations:
        cards = list(normal_reward_deck)
        reward_rng.shuffle(cards)
        normal_reward_deck = tuple(cards)
    normal, elite = shuffled_encounter_decks(region, state.ascension, rng)
    bosses = shuffled_boss_encounter_deck(region, monster_rng)
    map_ = ending_map(state.ascension) if region == RunRegion.ENDING else None
    result = replace(state, region=region,
                   current_room=RoomKind.CAMPFIRE if map_ else None,
                   floor_number=1,
                   shop_access=False, shop_open=False, shop_cards=(),
                   shop_relics=(), shop_potions=(), shop_purge_used=False,
                   campfire_action_used=False, run_map=map_,
                   map_position=map_.start if map_ else None,
                   map_revealed_positions=(frozenset({map_.start})
                                           if map_ else frozenset()),
                   normal_encounter_deck=normal, elite_encounter_deck=elite,
                   boss_encounter_deck=bosses,
                   event_deck=event_deck,
                   event_discard=() if state.event_deck_auto_refresh
                   else state.event_discard,
                   event_deck_rng_state=event_deck_rng.state,
                   normal_reward_deck=normal_reward_deck,
                   normal_reward_rng_state=reward_rng.state,
                   bosses_defeated_in_region=0,
                   pending_second_boss=False,
                   first_boss_encounter_key=None,
                   second_boss_encounter_key=None,
                   monster_rng_state=monster_rng.state,
                   encounter_rng_state=rng.state)
    return _resolve_run_effect(result, _ascension_transition_heal_effect(state.ascension))


def draw_next_encounter(state: RunState, kind: RoomKind) -> tuple[RunState, EncounterDefinition]:
    """Resolve a room's encounter, consuming its normal, elite, or boss list."""
    if kind == RoomKind.BOSS:
        if state.pending_second_boss:
            raise ValueError("start the second Act III boss through its transition")
        if not state.boss_encounter_deck:
            raise ValueError("boss encounter deck is empty")
        key = state.boss_encounter_deck[0]
        from .content.board_game.boss_encounters import BOSS_FACTORIES
        from .content.board_game.encounters import ENCOUNTERS
        catalog = state.encounter_catalog or {}
        encounter = (BOSS_FACTORIES[key](state.ascension)
                     if key in BOSS_FACTORIES and catalog.get(key) == ENCOUNTERS[key]
                     else catalog[key])
        return replace(state, boss_encounter_deck=state.boss_encounter_deck[1:]), encounter
    if kind not in (RoomKind.COMBAT, RoomKind.ELITE):
        raise ValueError("encounter draw requires a normal or elite room, or Act IV boss")
    deck = state.normal_encounter_deck if kind == RoomKind.COMBAT else state.elite_encounter_deck
    if not deck:
        raise ValueError("encounter deck is empty")
    catalog = state.encounter_catalog or {}
    encounter = catalog[deck[0]]
    field = "normal_encounter_deck" if kind == RoomKind.COMBAT else "elite_encounter_deck"
    return replace(state, **{field: deck[1:]}), encounter


def start_second_boss(state: RunState) -> tuple[RunState, EncounterDefinition]:
    """Draw the different Act III boss required by Ascension 13."""
    if not state.pending_second_boss:
        raise ValueError("no second Act III boss is pending")
    if state.pending_daily_random_transforms:
        raise ValueError("resolve Daily random Transform before the second boss")
    if state.pending_transform_rewards:
        raise ValueError("resolve Transform rewards before the second boss")
    if (state.pending_potions or state.pending_potion_rewards
            or state.pending_relic_rewards or state.pending_boss_relic_options
            or state.pending_boss_card_options or state.pending_rare_card_options
            or state.pending_normal_card_packs or state.pending_colorless_card_packs
            or state.pending_event_card_options or state.pending_gold_rewards
            or state.pending_upgrade_rewards or state.pending_sapphire_key):
        raise ValueError("resolve first boss rewards before the second boss")
    remaining = tuple(key for key in state.boss_encounter_deck
                      if (not ASCENSION_DOUBLE_BOSS.different_bosses
                          or key != state.first_boss_encounter_key))
    if not remaining:
        raise ValueError("no different Act III boss remains")
    drawn, encounter = draw_next_encounter(
        replace(state, boss_encounter_deck=remaining,
                pending_second_boss=False), RoomKind.BOSS)
    return replace(drawn, pending_second_boss=False,
                   second_boss_encounter_key=encounter.key), encounter


def move_to_map_room(state: RunState, destination: str) -> RunState:
    """Enter a higher room via a path, charged override, or one-use portal."""
    if state.run_map is None or state.map_position is None:
        raise ValueError("run has no active map")
    run_map = state.run_map
    origin = state.map_position
    room = run_map.room(destination)
    portal_index = next((index for index, relic in enumerate(state.relics)
                         if any(effect.type == EffectType.TELEPORT_TO_HIGHER_MAP_ROOM
                                for effect in relic.passive_effects)), None)
    if portal_index is not None:
        if room.row <= run_map.room(origin).row:
            raise ValueError("portal destination must be above the current room")
        result = replace(state,
                         relics=state.relics[:portal_index] + state.relics[portal_index + 1:],
                         relic_charges=(state.relic_charges[:portal_index]
                                        + state.relic_charges[portal_index + 1:]))
        return replace(enter_room(result, room.kind), map_position=destination,
                       map_revealed_positions=(result.map_revealed_positions
                                               | {destination}),
                       floor_number=state.floor_number + 1)
    if room.row != run_map.room(origin).row + 1:
        raise ValueError("map movement must advance one row")
    result = state
    if not run_map.has_path(origin, destination):
        if not run_map.has_exit_to_row(origin, room.row):
            raise ValueError("no path to the next row")
        override_index = next((index for index, relic in enumerate(state.relics)
                               if any(effect.type == EffectType.IGNORE_MAP_PATHS
                                      for effect in relic.passive_effects)
                               and state.relic_charges[index] is not None
                               and state.relic_charges[index] > 0), None)
        if override_index is None:
            raise ValueError("destination has no path or available path override")
        charges = list(state.relic_charges)
        charges[override_index] -= 1
        relics = state.relics
        if charges[override_index] == 0 and relics[override_index].consumed_when_charges_deplete:
            relics = relics[:override_index] + relics[override_index + 1:]
            del charges[override_index]
        result = replace(state, relics=relics, relic_charges=tuple(charges))
    return replace(enter_room(result, room.kind), map_position=destination,
                   map_revealed_positions=(result.map_revealed_positions
                                           | {destination}),
                   floor_number=state.floor_number + 1)


def observable_map_rooms(state: RunState) -> tuple[MapRoomObservation, ...]:
    """Project the true map without exposing face-down room tokens."""
    if state.run_map is None:
        return ()
    concealed = (state.run_mode == RunMode.DAILY
                 and DailyModifier.UNCERTAIN_FUTURE in state.daily_modifiers)
    return tuple(MapRoomObservation(
        room.key, room.row,
        None if concealed and room.map_token
        and room.key not in state.map_revealed_positions else room.kind,
        None if concealed and room.map_token
        and room.key not in state.map_revealed_positions else room.burning_elite)
        for room in state.run_map.rooms)


def enter_room(state: RunState, kind: RoomKind) -> RunState:
    """Resolve mapped relic effects when the run enters a room."""
    if state.player_hp <= 0:
        raise ValueError("a defeated player cannot enter a room")
    if state.event_replacement_pending:
        raise ValueError("resolve replacement Event before entering another room")
    if state.daily_event_completion_pending:
        raise ValueError("finish Daily Event before entering another room")
    if state.pending_daily_random_transforms:
        raise ValueError("resolve Daily random Transform before entering another room")
    if state.pending_transform_rewards:
        raise ValueError("resolve Transform rewards before entering another room")
    if (state.region == ASCENSION_DOUBLE_BOSS.region
            and state.ascension >= ASCENSION_DOUBLE_BOSS.minimum_ascension
            and 0 < state.bosses_defeated_in_region
            < ASCENSION_DOUBLE_BOSS.bosses_required):
        raise ValueError("fight the second Act III boss before entering a room")
    if (state.run_mode == RunMode.DAILY
            and not state.neow_daily_blessing_resolved):
        raise ValueError("resolve daily Neow before entering another room")
    if (state.neow_quick_start_target is not None
            and state.region == RunRegion.EXORDIUM):
        raise ValueError("finish Neow quick start through its merchant")
    if state.neow_boss_relic_rounds_remaining and not state.pending_boss_relic_options:
        raise ValueError("finish Neow boss relic rounds before entering another room")
    if state.pending_event_encounter is not None:
        raise ValueError("finish event encounter before entering another room")
    if state.pending_potion_rewards:
        raise ValueError("resolve potion rewards before entering another room")
    if state.pending_relic_rewards:
        raise ValueError("resolve relic rewards before entering another room")
    if state.pending_sapphire_key:
        raise ValueError("resolve Sapphire Key choice before entering another room")
    if state.pending_boss_relic_options:
        raise ValueError("resolve boss relic choice before entering another room")
    if state.pending_boss_card_options:
        raise ValueError("resolve boss card choice before entering another room")
    if state.pending_event_relic_key is not None:
        raise ValueError("resolve event relic before entering another room")
    if state.pending_drawn_curse_key is not None:
        raise ValueError("resolve drawn Curse before entering another room")
    if state.pending_rare_card_options:
        raise ValueError("resolve rare card choice before entering another room")
    if state.pending_normal_card_packs:
        raise ValueError("resolve normal card packs before entering another room")
    if state.pending_colorless_card_packs or state.pending_colorless_card_options:
        raise ValueError("resolve colorless card packs before entering another room")
    if state.pending_event_card_options:
        raise ValueError("resolve event card choice before entering another room")
    if state.pending_gold_rewards or state.pending_upgrade_rewards:
        raise ValueError("resolve remaining rewards before entering another room")
    if state.neow_starting_card_offered and not state.neow_blessing_offered:
        raise ValueError("receive Neow blessing before entering another room")
    if state.neow_blessing_options:
        raise ValueError("choose Neow blessing before entering another room")
    if state.neow_curse_wait_for_rewards:
        raise ValueError("resolve Neow Curse before entering another room")
    if not isinstance(kind, RoomKind):
        raise ValueError("unknown room kind")
    result = replace(state, current_room=kind, campfire_action_used=False,
                     shop_purge_used=False, shop_cards=(), shop_relics=(),
                     shop_potions=(), shop_open=False, shop_access=False,
                     active_event=None, event_resolved=False,
                     event_replacement_pending=False,
                     event_replacement_skipped_keys=frozenset(),
                     daily_event_completion_pending=False,
                     event_revealed_relic_index=None,
                     event_hidden_relic_index=None, event_stage=None,
                     event_die_success=None, event_die_rolls=(),
                     event_die_face=None, used_event_die_relic_effects=frozenset())
    if kind == RoomKind.TREASURE:
        key, relic_deck = draw_relic_key(state.relic_deck)
        if state.relic_catalog is None or key not in state.relic_catalog:
            raise NotImplementedError(f"treasure relic has no playable definition: {key}")
        return replace(result, relic_deck=relic_deck,
                       pending_relic_rewards=(key,))
    if kind != RoomKind.EVENT:
        return result
    for relic in state.relics:
        for triggered in relic.triggered_effects:
            if (triggered.trigger == Trigger.EVENT_ROOM_ENTERED
                    and (not triggered.requires_non_ending_region
                         or state.region != RunRegion.ENDING)):
                if triggered.probability != 1.0:
                    raise NotImplementedError("probabilistic room effect requires run RNG")
                for effect in triggered.effects:
                    result = _resolve_run_effect(result, effect)
    return draw_next_event(result) if result.event_deck else result


def _skip_first_exordium_event(state: RunState, event: EventDefinition) -> RunState:
    result = state
    if (not state.event_replacement_pending
            and event.first_exordium_skip_refund_relic is not None
            and any(relic.key == event.first_exordium_skip_refund_relic.key
                    for relic in state.relics)):
        result = replace(result, gold=max(0, result.gold - event.first_exordium_skip_refund_gold))
    if event.first_exordium_skip_marker is not None:
        result = equip_relic(result, event.first_exordium_skip_marker)
    return replace(result, active_event=None, event_stage=None,
                   event_replacement_pending=True,
                   event_replacement_skipped_keys=(
                       result.event_replacement_skipped_keys | {event.key}))


def start_event(state: RunState, event: EventDefinition) -> RunState:
    """Reveal an event in the current event room."""
    if state.current_room != RoomKind.EVENT or state.active_event is not None or state.event_resolved:
        raise ValueError("event requires an unresolved event room")
    if not isinstance(event, EventDefinition):
        raise ValueError("invalid event definition")
    if (state.event_replacement_pending
            and event.key in state.event_replacement_skipped_keys):
        raise ValueError("replacement Event cannot repeat a skipped Event")
    first_floor_skip = (event.first_exordium_floor_skip
                        and state.region == RunRegion.EXORDIUM
                        and state.floor_number == 2)
    if first_floor_skip and event.first_exordium_skip_option is None:
        return _skip_first_exordium_event(state, event)
    delayed_skip = first_floor_skip and event.first_exordium_skip_option is not None
    replacement_pending = state.event_replacement_pending and delayed_skip
    skipped_keys = (state.event_replacement_skipped_keys
                    if replacement_pending else frozenset())
    rng = RNG(state.event_rng_state)
    revealed_relic_index = None
    hidden_relic_index = None
    if event.reveal_payable_relic or event.select_hidden_payable_relic:
        if any(relic.usable_as_payment is None for relic in state.relics):
            raise NotImplementedError("event relic payment eligibility is unmapped")
        shuffled = list(range(len(state.relics)))
        rng.shuffle(shuffled)
        selected = next((index for index in shuffled
                         if state.relics[index].usable_as_payment is True
                         and (not state.relics[index].payment_requires_charge
                              or state.relic_charges[index] != 0)), None)
        if event.reveal_payable_relic:
            revealed_relic_index = selected
        else:
            hidden_relic_index = selected
    if event.reveal_master_deck_cards:
        indices = list(range(len(state.deck)))
        rng.shuffle(indices)
        return replace(state, active_event=event, event_rng_state=rng.state,
                       event_replacement_pending=replacement_pending,
                       event_replacement_skipped_keys=skipped_keys,
                       event_revealed_card_indices=tuple(indices[:event.reveal_master_deck_cards]),
                       event_revealed_relic_index=revealed_relic_index,
                       event_hidden_relic_index=hidden_relic_index,
                       event_stage="intro", event_die_success=None,
                       event_die_rolls=(), event_die_face=None,
                       used_event_die_relic_effects=frozenset())
    return replace(state, active_event=event, event_rng_state=rng.state,
                   event_replacement_pending=replacement_pending,
                   event_replacement_skipped_keys=skipped_keys,
                   event_revealed_card_indices=(),
                   event_revealed_relic_index=revealed_relic_index,
                   event_hidden_relic_index=hidden_relic_index,
                   event_stage="intro", event_die_success=None,
                   event_die_rolls=(), event_die_face=None,
                   used_event_die_relic_effects=frozenset())


def draw_next_event(state: RunState) -> RunState:
    """Reveal physical Event cards, replacing first Exordium skips in one room."""
    if (state.current_room != RoomKind.EVENT or state.active_event is not None
            or state.event_resolved):
        raise ValueError("Event draw requires an unresolved Event room")
    if state.event_catalog is None:
        raise ValueError("Event catalog is unavailable")
    if not state.event_deck:
        raise ValueError("physical Event deck is empty")
    result = state
    while result.event_deck:
        key = result.event_deck[0]
        result = replace(result, event_deck=result.event_deck[1:],
                         event_discard=result.event_discard + (key,))
        result = start_event(result, result.event_catalog[key])
        if result.active_event is not None or not result.event_replacement_pending:
            break
    return result


def _revealed_card_is_removable(state: RunState, slot: int) -> bool:
    return (slot < len(state.event_revealed_card_indices)
            and _can_remove_deck_card(state, state.event_revealed_card_indices[slot]))


def _has_removable_revealed_card(state: RunState) -> bool:
    return any(_revealed_card_is_removable(state, slot)
               for slot in range(len(state.event_revealed_card_indices)))


def _event_character_effects(state: RunState, option: EventOptionDefinition) -> tuple[Effect, ...]:
    return tuple(effect for effect in option.effects
                 if not _effect_excludes_run_character(state, effect))


def _paid_deck_service_error(state: RunState, option: EventOptionDefinition) -> str | None:
    pays_gold = False
    for effect in _event_character_effects(state, option):
        if (effect.required_event_die_success is not None
                or effect.required_selected_card_rarity is not None):
            continue
        if effect.type == EffectType.LOSE_GOLD and not effect.requires_purgeable_master_deck_card:
            pays_gold = True
        if (pays_gold and effect.type == EffectType.REMOVE_MASTER_DECK_CARDS
                and not _eligible_removal_indices(state, effect.allowed_card_rarities)):
            return "paid event removal requires a removable card"
        if (pays_gold and effect.type in (EffectType.UPGRADE_MASTER_DECK_CARDS,
                                          EffectType.UPGRADE_FIRST_MASTER_DECK_CARD)
                and not _eligible_upgrade_indices(
                    state, effect.required_card_kind, effect.required_card_tag)):
            return "paid event upgrade requires an upgradable card"
    return None


def _event_can_remove_then_upgrade(state: RunState, option: EventOptionDefinition) -> bool:
    if not option.min_upgradable_cards:
        return True
    removal = None
    for effect in _event_character_effects(state, option):
        if (effect.required_event_die_success is not None
                or effect.required_selected_card_rarity is not None):
            continue
        if effect.type == EffectType.REMOVE_MASTER_DECK_CARDS:
            removal = effect
        elif effect.type == EffectType.UPGRADE_MASTER_DECK_CARDS and removal is not None:
            upgradable = set(_eligible_upgrade_indices(state, effect.required_card_kind))
            removable = set(_eligible_removal_indices(state, removal.allowed_card_rarities))
            count = min(removal.amount, len(removable))
            forced_upgrade_removals = max(0, count - len(removable - upgradable))
            return len(upgradable) - forced_upgrade_removals >= min(
                option.min_upgradable_cards, effect.amount)
    return True


def _event_transform_error(state: RunState, option: EventOptionDefinition) -> str | None:
    transforms = tuple(effect for effect in _event_character_effects(state, option)
                       if effect.type == EffectType.TRANSFORM_MASTER_DECK_CARDS)
    if not transforms and option.next_stage is not None and option.min_transformable_cards:
        assert state.active_event is not None
        following = tuple(choice for choice in state.active_event.options
                          if choice.stage == option.next_stage)
        if len(following) == 1:
            transforms = tuple(effect for effect in _event_character_effects(state, following[0])
                               if effect.type == EffectType.TRANSFORM_MASTER_DECK_CARDS)
    if not transforms and not option.min_transformable_cards:
        return None
    include_curses = any(effect.include_purgeable_curses for effect in transforms)
    eligible = _eligible_transform_indices(state, include_curses=include_curses)
    if len(eligible) < option.min_transformable_cards:
        return "event option requires more transformable cards"
    transform_count = max((
        min(effect.amount, len(_eligible_transform_indices(
            state, include_curses=effect.include_purgeable_curses)))
        for effect in transforms
    ), default=0)
    return _transform_replacement_error(state, transform_count)


def _event_has_normal_reward_capacity(state: RunState, option: EventOptionDefinition) -> bool:
    count = sum(effect.amount for effect in _event_character_effects(state, option)
                if effect.type == EffectType.GAIN_RANDOM_NORMAL_CARDS
                and effect.required_event_die_success is None
                and effect.required_selected_card_rarity is None
                and not effect.requires_purgeable_master_deck_card)
    return _has_normal_reward_capacity(state, count)


def available_event_options(state: RunState) -> tuple[str, ...]:
    """Visible event options currently affordable by the player."""
    if (state.active_event is None or state.current_room != RoomKind.EVENT
            or state.player_hp <= 0):
        return ()
    if (state.pending_event_relic_key is not None
            or state.pending_event_card_options or state.pending_normal_card_options
            or state.pending_normal_card_packs
            or state.pending_colorless_card_options
            or state.pending_colorless_card_packs):
        return ()
    if (state.active_event.first_exordium_skip_option is not None
            and state.region == RunRegion.EXORDIUM
            and state.floor_number == 2):
        return (state.active_event.first_exordium_skip_option,)
    upgradable = sum(state.cards[key].upgrade is not None
                     for key in state.deck)
    return tuple(option.key for option in state.active_event.options
                 if (option.stage == state.event_stage
                     and (option.excluded_character is None
                          or option.excluded_character != state.character)
                     and (not option.opens_shop or state.character is not None)
                     and (option.required_event_die_success is None
                          or option.required_event_die_success == state.event_die_success)
                     and (option.required_potion is None
                          or any(potion.key == option.required_potion.key
                                 for potion in state.potions))
                     and (not option.required_event_die_faces
                          or state.event_die_face in option.required_event_die_faces)
                     and (option.consumes_event_die_relic_effect is None
                          or option.consumes_event_die_relic_effect
                          not in state.used_event_die_relic_effects)
                     and state.gold >= option.min_gold
                     and (option.required_relic is None
                          or any(relic.key == option.required_relic.key
                                 for relic in state.relics))
                     and len(state.deck) >= option.min_master_deck_cards
                     and _event_transform_error(state, option) is None
                     and _event_has_normal_reward_capacity(state, option)
                     and upgradable >= option.min_upgradable_cards
                     and _event_can_remove_then_upgrade(state, option)
                     and _paid_deck_service_error(state, option) is None
                     and (not option.min_payable_relics
                          or _payable_relic_count(state) >= option.min_payable_relics)
                     and len(state.potions) >= option.min_potions
                     and all(len(_eligible_removal_indices(state, effect.allowed_card_rarities))
                             >= effect.amount for effect in _event_character_effects(state, option)
                             if effect.allowed_card_rarities)
                     and (option.revealed_card_slot is None
                          or _revealed_card_is_removable(state, option.revealed_card_slot))
                     and (not option.only_if_no_revealed_cards
                          or not _has_removable_revealed_card(state))
                     and (option.encounter_deck is None
                          or bool(state.normal_encounter_deck if option.encounter_deck == RoomKind.COMBAT
                                  else state.elite_encounter_deck))))


def choose_event_option(state: RunState, option_key: str, *,
                        remove_card_indices: tuple[int, ...] | None = None,
                        transform_card_indices: tuple[int, ...] | None = None,
                        upgrade_card_indices: tuple[int, ...] | None = None,
                        pay_relic_index: int | None = None,
                        pay_potion_index: int | None = None,
                        rare_reward_sources: tuple[BoardGameClass, ...] | None = None) -> RunState:
    """Resolve one visible option in effect order, consuming this event."""
    if state.active_event is None or state.current_room != RoomKind.EVENT:
        raise ValueError("no active event")
    if state.player_hp <= 0:
        raise ValueError("defeated run cannot choose an event option")
    if (state.pending_event_relic_key is not None
            or state.pending_event_card_options or state.pending_normal_card_options
            or state.pending_normal_card_packs
            or state.pending_colorless_card_options
            or state.pending_colorless_card_packs):
        raise ValueError("resolve pending event reward before another event choice")
    option = next((option for option in state.active_event.options
                   if option.key == option_key and option.stage == state.event_stage), None)
    if option is None:
        raise ValueError("unknown event option")
    if (state.active_event.first_exordium_skip_option is not None
            and state.region == RunRegion.EXORDIUM
            and state.floor_number == 2):
        if option_key != state.active_event.first_exordium_skip_option:
            raise ValueError("first Exordium Event requires its skip choice")
        if any(value is not None for value in (
                remove_card_indices, transform_card_indices,
                upgrade_card_indices, pay_relic_index, pay_potion_index,
                rare_reward_sources)):
            raise ValueError("first Exordium skip choice takes no selection")
        result = _skip_first_exordium_event(state, state.active_event)
        return draw_next_event(result) if result.event_deck else result
    if (option.excluded_character is not None
            and option.excluded_character == state.character):
        raise ValueError("event option excludes this character")
    if option.opens_shop and state.character is None:
        raise ValueError("shop event requires a board-game character")
    if (option.required_event_die_success is not None
            and option.required_event_die_success != state.event_die_success):
        raise ValueError("event option requires a different die outcome")
    if (option.required_potion is not None
            and not any(potion.key == option.required_potion.key
                        for potion in state.potions)):
        raise ValueError("event option requires an owned potion")
    if (option.required_event_die_faces
            and state.event_die_face not in option.required_event_die_faces):
        raise ValueError("event option requires a different die face")
    if (option.consumes_event_die_relic_effect is not None
            and option.consumes_event_die_relic_effect
            in state.used_event_die_relic_effects):
        raise ValueError("event die relic was already used")
    if state.gold < option.min_gold:
        raise ValueError("event option requires more gold")
    if (option.required_relic is not None
            and not any(relic.key == option.required_relic.key
                        for relic in state.relics)):
        raise ValueError("event option requires an owned relic")
    if len(state.deck) < option.min_master_deck_cards:
        raise ValueError("event option requires more master-deck cards")
    transform_error = _event_transform_error(state, option)
    if transform_error is not None:
        raise ValueError(transform_error)
    if not _event_has_normal_reward_capacity(state, option):
        raise ValueError("not enough cards for random normal rewards")
    if (option.min_upgradable_cards
            and sum(state.cards[key].upgrade is not None
                    for key in state.deck) < option.min_upgradable_cards):
        raise ValueError("event option requires more upgradable cards")
    if not _event_can_remove_then_upgrade(state, option):
        raise ValueError("event option must leave upgradable cards after removal")
    if (option.min_payable_relics
            and _payable_relic_count(state) < option.min_payable_relics):
        raise ValueError("event option requires a payable relic")
    if len(state.potions) < option.min_potions:
        raise ValueError("event option requires a potion")
    effects = _event_character_effects(state, option)
    if any(len(_eligible_removal_indices(state, effect.allowed_card_rarities))
           < effect.amount for effect in effects
           if effect.allowed_card_rarities):
        raise ValueError("event option requires a card of an allowed rarity")
    paid_service_error = _paid_deck_service_error(state, option)
    if paid_service_error is not None:
        raise ValueError(paid_service_error)
    if (option.revealed_card_slot is not None
            and not _revealed_card_is_removable(state, option.revealed_card_slot)):
        raise ValueError("event option requires a removable revealed card")
    if option.only_if_no_revealed_cards and _has_removable_revealed_card(state):
        raise ValueError("event option requires no removable revealed cards")
    result = state
    selected_card_rarity = None
    removal = next((effect for effect in effects
                    if effect.type == EffectType.REMOVE_MASTER_DECK_CARDS), None)
    if removal is not None and any(effect.required_selected_card_rarity is not None
                                   for effect in effects):
        eligible = _eligible_removal_indices(state, removal.allowed_card_rarities)
        if eligible:
            if remove_card_indices is None:
                if len(eligible) != 1:
                    raise ValueError("choose one master-deck card for rarity outcome")
                selected_index = eligible[0]
            elif len(remove_card_indices) == 1 and remove_card_indices[0] in eligible:
                selected_index = remove_card_indices[0]
            else:
                raise ValueError("choose one purgeable master-deck card")
            selected_card_rarity = state.cards[state.deck[selected_index]].rarity
            if selected_card_rarity is None:
                raise NotImplementedError("selected card rarity is unmapped")
    used_removal_choice = False
    used_transform_choice = False
    used_upgrade_choice = False
    used_payment_choice = False
    used_relic_choice = False
    used_potion_choice = False
    used_rare_sources = False
    for position, effect in enumerate(effects):
        if effect.required_selected_card_rarity is not None:
            if selected_card_rarity != effect.required_selected_card_rarity:
                continue
            effect = replace(effect, required_selected_card_rarity=None)
        if effect.required_event_die_success is not None:
            if result.event_die_success is None:
                raise ValueError("event die outcome is unavailable")
            if result.event_die_success != effect.required_event_die_success:
                continue
            effect = replace(effect, required_event_die_success=None)
        if effect.type == EffectType.PAY_CHOSEN_RELIC:
            if used_payment_choice:
                raise NotImplementedError("multiple event relic payments")
            if pay_relic_index is None:
                raise ValueError("event option requires a relic payment choice")
            result = pay_relic(result, pay_relic_index)
            used_payment_choice = True
            used_relic_choice = True
        elif effect.type == EffectType.PAY_RANDOM_RELIC:
            if used_payment_choice:
                raise NotImplementedError("multiple event relic payments")
            if result.event_hidden_relic_index is None:
                raise ValueError("event has no payable relic")
            result = pay_relic(result, result.event_hidden_relic_index)
            used_payment_choice = True
        elif effect.type == EffectType.PAY_POTION:
            if used_potion_choice:
                raise NotImplementedError("multiple event potion payments")
            chosen_potion_index = pay_potion_index
            if chosen_potion_index is None and option.required_potion is not None:
                chosen_potion_index = next(
                    index for index, potion in enumerate(result.potions)
                    if potion.key == option.required_potion.key)
            if chosen_potion_index is None:
                raise ValueError("event option requires a potion payment choice")
            if not 0 <= chosen_potion_index < len(result.potions):
                raise IndexError("potion payment index out of range")
            if (option.required_potion is not None
                    and result.potions[chosen_potion_index].key != option.required_potion.key):
                raise ValueError("event option requires its named potion as payment")
            result = replace(result, potions=(result.potions[:chosen_potion_index]
                                              + result.potions[chosen_potion_index + 1:]))
            used_potion_choice = True
        elif effect.type == EffectType.PAY_REVEALED_RELIC:
            if used_payment_choice:
                raise NotImplementedError("multiple event relic payments")
            if result.event_revealed_relic_index is None:
                raise ValueError("event has no revealed payable relic")
            result = pay_relic(result, result.event_revealed_relic_index)
            used_payment_choice = True
        elif effect.type == EffectType.EXCHANGE_RELIC_FOR_GOLD:
            if used_payment_choice:
                raise NotImplementedError("multiple event relic exchanges")
            if pay_relic_index is None:
                raise ValueError("event option requires a relic payment choice")
            if not 0 <= pay_relic_index < len(result.relics):
                raise IndexError("relic payment index out of range")
            paid = pay_relic(result, pay_relic_index)
            price = result.relics[pay_relic_index].price
            if price is None:
                raise NotImplementedError("relic trade price is unmapped")
            result = _resolve_run_effect(paid, Effect(EffectType.GAIN_GOLD,
                                                        price, Target.SELF))
            used_payment_choice = True
            used_relic_choice = True
        elif effect.type == EffectType.REMOVE_REVEALED_MASTER_DECK_CARD:
            assert option.revealed_card_slot is not None
            index = state.event_revealed_card_indices[option.revealed_card_slot]
            result = remove_deck_card(result, index)
        elif effect.type == EffectType.REMOVE_MASTER_DECK_CARDS:
            if used_removal_choice:
                raise NotImplementedError("multiple event removal choices")
            result = _remove_chosen_deck_cards(result, effect.amount,
                                                remove_card_indices,
                                                effect.allowed_card_rarities)
            used_removal_choice = True
        elif effect.type == EffectType.TRANSFORM_MASTER_DECK_CARDS:
            if used_transform_choice:
                raise NotImplementedError("multiple event transform choices")
            result = _transform_chosen_deck_cards(
                result, effect.amount, transform_card_indices,
                include_curses=effect.include_purgeable_curses)
            used_transform_choice = True
        elif effect.type == EffectType.UPGRADE_FIRST_MASTER_DECK_CARD:
            result = _upgrade_chosen_deck_cards(result, effect.amount, None,
                                                 card_tag=effect.required_card_tag,
                                                 choose_first=True)
        elif effect.type == EffectType.UPGRADE_MASTER_DECK_CARDS:
            if used_upgrade_choice:
                raise NotImplementedError("multiple event upgrade choices")
            if (used_removal_choice
                    and len(_eligible_upgrade_indices(result, effect.required_card_kind))
                    < min(option.min_upgradable_cards, effect.amount)):
                raise ValueError("event removal must leave enough upgradable cards")
            result = _upgrade_chosen_deck_cards(result, effect.amount,
                                                 upgrade_card_indices,
                                                 card_kind=effect.required_card_kind)
            used_upgrade_choice = True
        elif effect.type == EffectType.GAIN_RANDOM_RELIC:
            result = _resolve_run_effect(result, effect,
                                         reward_source=state.active_event.key)
            result = replace(result,
                             pending_event_relic_followup=effects[position + 1:])
            break
        else:
            result = _resolve_run_effect(result, effect,
                                         reward_source=state.active_event.key,
                                         rare_reward_sources=(rare_reward_sources
                                                              if effect.type == EffectType.OFFER_RARE_CARD_CHOICE
                                                              else None))
            if effect.type == EffectType.OFFER_RARE_CARD_CHOICE:
                used_rare_sources = True
    if remove_card_indices is not None and not used_removal_choice:
        raise ValueError("event option does not remove a deck card")
    if transform_card_indices is not None and not used_transform_choice:
        raise ValueError("event option does not transform a deck card")
    if upgrade_card_indices is not None and not used_upgrade_choice:
        raise ValueError("event option does not upgrade a deck card")
    if pay_relic_index is not None and not used_relic_choice:
        raise ValueError("event option does not exchange a relic")
    if pay_potion_index is not None and not used_potion_choice:
        raise ValueError("event option does not exchange a potion")
    if rare_reward_sources is not None and not used_rare_sources:
        raise ValueError("event option does not offer a rare card choice")
    if option.consumes_event_die_relic_effect is not None:
        result = replace(result, used_event_die_relic_effects=(
            result.used_event_die_relic_effects
            | {option.consumes_event_die_relic_effect}))
    if option.encounter_pool:
        rng = RNG(result.event_rng_state)
        selected = option.encounter_pool[int(rng.random() * len(option.encounter_pool))]
        result = replace(result, event_rng_state=rng.state,
                         pending_event_encounter=selected,
                         pending_event_encounter_reward=option.combat_reward)
    elif option.encounter_deck is not None:
        result, selected = draw_next_encounter(result, option.encounter_deck)
        result = replace(result, pending_event_encounter=selected,
                         pending_event_encounter_reward=option.combat_reward or selected.reward)
    if option.opens_shop:
        result = open_shop(replace(result, shop_access=True))
    if option.next_stage is not None:
        return replace(result, event_stage=option.next_stage)
    result = replace(result, active_event=None, event_resolved=True,
                     event_revealed_card_indices=(),
                     event_revealed_relic_index=None,
                     event_hidden_relic_index=None, event_stage=None)
    return _settle_daily_event_if_ready(result)


def rest_at_campfire(state: RunState, *,
                     remove_card_index: int | None = None) -> RunState:
    """Resolve Rest, including an optional master-deck removal offer."""
    if state.pending_gold_rewards or state.pending_upgrade_rewards:
        raise ValueError("resolve remaining rewards before Rest")
    if state.current_room != RoomKind.CAMPFIRE or state.campfire_action_used:
        raise ValueError("Rest requires an unused campfire action")
    if any(relic.prevents_campfire_rest for relic in state.relics):
        raise ValueError("campfire Rest is disabled by an owned relic")
    if (state.run_mode == RunMode.DAILY
            and any(DAILY_MODIFIER_DEFINITIONS.get(modifier, None) is not None
                    and DAILY_MODIFIER_DEFINITIONS[modifier].prevents_campfire_rest
                    for modifier in state.daily_modifiers)):
        raise ValueError("campfire Rest is disabled by a daily modifier")
    offers_removal = any(
        effect.type == EffectType.OFFER_MASTER_DECK_CARD_REMOVAL
        for relic in state.relics for triggered in relic.triggered_effects
        if triggered.trigger == Trigger.CAMPFIRE_REST
        for effect in triggered.effects
    )
    if remove_card_index is not None and not offers_removal:
        raise ValueError("no card-removal offer is available at Rest")
    result = _resolve_run_effect(state, Effect(EffectType.HEAL, 3, Target.SELF))
    for relic in state.relics:
        for triggered in relic.triggered_effects:
            if triggered.trigger == Trigger.CAMPFIRE_REST:
                if triggered.probability != 1.0:
                    raise NotImplementedError("probabilistic Rest effect requires run RNG")
                for effect in triggered.effects:
                    if effect.type == EffectType.OFFER_MASTER_DECK_CARD_REMOVAL:
                        if remove_card_index is not None:
                            result = remove_deck_card(result, remove_card_index)
                    else:
                        result = _resolve_run_effect(result, effect)
    return replace(result, campfire_action_used=True)


def smith_at_campfire(state: RunState, card_index: int) -> RunState:
    """Upgrade one chosen master-deck card at a campfire."""
    if state.pending_gold_rewards or state.pending_upgrade_rewards:
        raise ValueError("resolve remaining rewards before Smith")
    if state.current_room != RoomKind.CAMPFIRE or state.campfire_action_used:
        raise ValueError("Smith requires an unused campfire action")
    if any(relic.prevents_campfire_smith for relic in state.relics):
        raise ValueError("campfire Smith is disabled by an owned relic")
    if not 0 <= card_index < len(state.deck):
        raise IndexError("master deck index out of range")
    if state.cards[state.deck[card_index]].upgrade is None:
        raise ValueError("chosen card cannot be upgraded")
    return replace(_upgrade_chosen_deck_cards(state, 1, (card_index,)),
                   campfire_action_used=True)


def recall_at_campfire(state: RunState) -> RunState:
    """Use the campfire action to claim the Ruby Key."""
    if state.pending_gold_rewards or state.pending_upgrade_rewards:
        raise ValueError("resolve remaining rewards before Recall")
    if state.current_room != RoomKind.CAMPFIRE or state.campfire_action_used:
        raise ValueError("Recall requires an unused campfire action")
    if ActKey.RUBY in state.act_keys:
        raise ValueError("Ruby Key is already owned")
    return replace(_resolve_run_effect(state, CAMPFIRE_RECALL.reward),
                   campfire_action_used=True)


def begin_combat(state: RunState,
                 enemy: EncounterDefinition | EnemyDefinition | tuple[EnemyDefinition, ...], *,
                 seed: int = 0, encounter_key: str | None = None,
                 enemy_rows: tuple[int, ...] | None = None) -> GameState:
    if (state.region == ASCENSION_DOUBLE_BOSS.region
            and state.ascension >= ASCENSION_DOUBLE_BOSS.minimum_ascension
            and state.current_room == RoomKind.BOSS
            and state.bosses_defeated_in_region
            >= ASCENSION_DOUBLE_BOSS.bosses_required):
        raise ValueError("both Act III bosses were already defeated")
    if state.pending_second_boss:
        raise ValueError("start the second Act III boss before combat")
    if state.neow_boss_relic_rounds_remaining and not state.pending_boss_relic_options:
        raise ValueError("finish Neow boss relic rounds before starting combat")
    if state.player_hp <= 0:
        raise ValueError("a defeated player cannot start combat")
    if state.pending_daily_random_transforms:
        raise ValueError("resolve Daily random Transform before starting combat")
    if state.pending_transform_rewards:
        raise ValueError("resolve Transform rewards before starting combat")
    if state.pending_potions:
        raise ValueError("resolve pending potions before starting combat")
    if state.pending_potion_rewards:
        raise ValueError("resolve potion rewards before starting combat")
    if state.pending_relic_rewards:
        raise ValueError("resolve relic rewards before starting combat")
    if state.pending_sapphire_key:
        raise ValueError("resolve Sapphire Key choice before starting combat")
    if state.pending_boss_relic_options:
        raise ValueError("resolve boss relic choice before starting combat")
    if state.pending_boss_card_options:
        raise ValueError("resolve boss card choice before starting combat")
    if state.pending_event_relic_key is not None:
        raise ValueError("resolve event relic before starting combat")
    if state.pending_drawn_curse_key is not None:
        raise ValueError("resolve drawn Curse before starting combat")
    if state.pending_rare_card_options:
        raise ValueError("resolve rare card choice before starting combat")
    if state.pending_normal_card_packs:
        raise ValueError("resolve normal card packs before starting combat")
    if state.pending_colorless_card_packs or state.pending_colorless_card_options:
        raise ValueError("resolve colorless card packs before starting combat")
    if state.pending_event_card_options:
        raise ValueError("resolve event card choice before starting combat")
    if state.pending_gold_rewards or state.pending_upgrade_rewards:
        raise ValueError("resolve remaining rewards before starting combat")
    if state.neow_starting_card_offered and not state.neow_blessing_offered:
        raise ValueError("receive Neow blessing before starting combat")
    if state.neow_blessing_options:
        raise ValueError("choose Neow blessing before starting combat")
    if state.neow_curse_wait_for_rewards:
        raise ValueError("resolve Neow Curse before starting combat")
    from .content.board_game.encounter_rewards import ENCOUNTER_REWARDS
    from .content.board_game.encounters import ASCENSION_FACTORIES, ENCOUNTERS
    from .content.board_game.boss_encounters import BOSS_FACTORIES

    selected_enemy = enemy
    if isinstance(enemy, EncounterDefinition) and ENCOUNTERS.get(enemy.key) is enemy:
        factory = ASCENSION_FACTORIES.get(enemy.key)
        if factory is not None:
            enemy = factory(state.ascension)

    defined_reward = None
    if isinstance(enemy, EncounterDefinition):
        if encounter_key is not None or enemy_rows is not None:
            raise ValueError("encounter definition already sets key and rows")
        encounter_key = enemy.key
        enemy_rows = enemy.rows
        enemy_members = enemy.enemies
        primary_enemy = enemy.enemies[0]
        defined_reward = enemy.reward
    elif isinstance(enemy, tuple):
        if not enemy or any(not isinstance(member, EnemyDefinition)
                            for member in enemy):
            raise ValueError("encounter must contain enemy definitions")
        enemy_members = enemy
        primary_enemy = enemy[0]
    elif isinstance(enemy, EnemyDefinition):
        enemy_members = None
        primary_enemy = enemy
    else:
        raise ValueError("encounter must contain enemy definitions")
    if state.pending_event_encounter is not None:
        if (not isinstance(selected_enemy, EncounterDefinition)
                or selected_enemy != state.pending_event_encounter):
            raise ValueError("begin the selected event encounter")
        defined_reward = state.pending_event_encounter_reward
    reward_key = primary_enemy.key if encounter_key is None and enemy_members is None else encounter_key
    if (state.region == ASCENSION_DOUBLE_BOSS.region
            and state.ascension >= ASCENSION_DOUBLE_BOSS.minimum_ascension
            and state.bosses_defeated_in_region
            == ASCENSION_DOUBLE_BOSS.bosses_required - 1
            and state.current_room == RoomKind.BOSS
            and encounter_key != state.second_boss_encounter_key):
        raise ValueError("begin the selected second Act III boss")
    if (encounter_key is not None and encounter_key not in ENCOUNTER_REWARDS
            and defined_reward is None):
        raise ValueError(f"unknown encounter reward key: {encounter_key}")
    monster_pools = state.monster_variant_pools.copy()
    monster_rng = RNG(state.monster_rng_state)
    if isinstance(enemy, EncounterDefinition) and enemy.variant_pools:
        selected = []
        for baseline, pool in zip(enemy.enemies, enemy.variant_pools):
            if pool is None:
                selected.append(baseline)
                continue
            remaining = list(monster_pools.get(pool.key, ()))
            if not remaining:
                remaining = list(range(len(pool.variants)))
                monster_rng.shuffle(remaining)
            selected.append(pool.variants[remaining.pop(0)])
            monster_pools[pool.key] = tuple(remaining)
        enemy_members = tuple(selected)
    burning_elite = (state.current_room == RoomKind.ELITE
                     and state.run_map is not None
                     and state.map_position is not None
                     and state.run_map.room(state.map_position).burning_elite)
    event_used_effects = (state.used_event_die_relic_effects
                          if state.pending_event_encounter is not None
                          else frozenset())
    initial_relic_uses = tuple(
        1 if any(effect.type in event_used_effects
                 for effect in relic.active_effects) else 0
        for relic in state.relics)
    combat = new_game(seed=seed, deck=state.deck, cards=state.cards,
                    relics=state.relics, player_hp=state.player_hp,
                    player_max_hp=state.player_max_hp, player_gold=state.gold,
                    potions=state.potions, enemy=primary_enemy if enemy_members is None else None,
                    potion_capacity=state.potion_capacity,
                    potion_deck=state.potion_deck,
                    potion_catalog=state.potion_catalog,
                    relic_deck=state.relic_deck,
                    relic_catalog=state.relic_catalog,
                    orb_slots=state.orb_slots, enemies=enemy_members,
                    enemy_rows=enemy_rows,
                    boss_enemy_index=(0 if state.current_room == RoomKind.BOSS
                                      or encounter_key in BOSS_FACTORIES else None),
                    initial_relic_uses=initial_relic_uses,
                    character=state.character,
                    post_start_effects=(BURNING_ELITE_EFFECT,) if burning_elite else ())
    combat.encounter_reward_key = (reward_key
                                   if reward_key in ENCOUNTER_REWARDS
                                   or defined_reward is not None else None)
    combat.encounter_reward = defined_reward
    combat.monster_variant_pools = monster_pools
    combat.monster_rng_state = monster_rng.state
    return combat


def finish_combat(state: RunState, combat: GameState, *,
                  encounter_reward: EncounterRewardDefinition | None = None,
                  ascension: int = 0,
                  boss_rare_sources: tuple[BoardGameClass, ...] | None = None) -> RunState:
    """Carry persistent resources from a won combat back into the run."""
    if (state.region == ASCENSION_DOUBLE_BOSS.region
            and state.ascension >= ASCENSION_DOUBLE_BOSS.minimum_ascension
            and state.current_room == RoomKind.BOSS
            and state.bosses_defeated_in_region
            >= ASCENSION_DOUBLE_BOSS.bosses_required):
        raise ValueError("both Act III bosses were already defeated")
    if (state.region == ASCENSION_DOUBLE_BOSS.region
            and state.ascension >= ASCENSION_DOUBLE_BOSS.minimum_ascension
            and state.bosses_defeated_in_region
            == ASCENSION_DOUBLE_BOSS.bosses_required - 1
            and state.current_room == RoomKind.BOSS
            and (state.pending_second_boss
                 or combat.encounter_reward_key != state.second_boss_encounter_key)):
        raise ValueError("finish the selected second Act III boss")
    if not 0 <= ascension <= 20:
        raise ValueError("ascension must be from 0 to 20")
    if combat.winner != "player" or combat.player_hp <= 0:
        raise ValueError("only a won combat can be finished")
    if combat.pending_potions:
        raise ValueError("resolve pending combat potions before finishing")
    if combat.pending_courier_deck_choice or combat.pending_purchase_offer is not None:
        raise ValueError("resolve combat purchase before finishing")
    if combat.potion_capacity != state.potion_capacity:
        raise ValueError("combat potion capacity does not match the run")
    if (state.pending_event_encounter is not None
            and (combat.encounter_reward != state.pending_event_encounter_reward
                 or combat.encounter_reward_key != state.pending_event_encounter.key)):
        raise ValueError("combat does not match the selected event encounter")
    if (state.pending_event_encounter is not None and encounter_reward is not None
            and encounter_reward != state.pending_event_encounter_reward):
        raise ValueError("event encounter reward cannot be replaced")
    if tuple(combat.relics) != state.relics + combat.purchased_relics:
        raise ValueError("combat relics do not match the run")
    result = replace(state, player_hp=combat.player_hp,
                     player_max_hp=combat.player_max_hp,
                     player_block=combat.block,
                     gold=combat.player_gold,
                     potions=tuple(combat.potions),
                     potion_deck=combat.potion_deck,
                     relic_deck=combat.relic_deck,
                     relics=state.relics + combat.purchased_relics,
                     monster_variant_pools=combat.monster_variant_pools.copy(),
                     monster_rng_state=combat.monster_rng_state,
                     pending_event_encounter=None,
                     pending_event_encounter_reward=None,
                     relic_charges=(state.relic_charges
                                    + tuple(relic.initial_charges
                                            for relic in combat.purchased_relics)))
    result = _apply_daily_modifier_trigger(result, Trigger.COMBAT_END)
    if result.player_hp <= 0:
        return result
    if (state.run_mode == RunMode.DAILY
            and state.current_room == RoomKind.COMBAT
            and DailyModifier.VINTAGE in state.daily_modifiers):
        replacement = DAILY_MODIFIER_DEFINITIONS[
            DailyModifier.VINTAGE].encounter_card_reward_replacement
        assert replacement is not None
        result = _resolve_run_effect(result, replacement,
                                     reward_source="daily:vintage:encounter")
    elif (state.current_room in DEFAULT_COMBAT_CARD_REWARD.room_kinds
          and state.normal_reward_deck):
        result = _resolve_run_effect(result, DEFAULT_COMBAT_CARD_REWARD.effect)
    if (state.current_room == RoomKind.ELITE and state.run_map is not None
            and state.map_position is not None
            and state.run_map.room(state.map_position).burning_elite):
        result = _resolve_run_effect(result, EMERALD_KEY_REWARD_EFFECT)
    if encounter_reward is None:
        encounter_reward = combat.encounter_reward
    if encounter_reward is None and combat.encounter_reward_key is not None:
        from .content.board_game.encounter_rewards import ENCOUNTER_REWARDS
        encounter_reward = ENCOUNTER_REWARDS[combat.encounter_reward_key]
    if encounter_reward is not None:
        for effect in encounter_reward.effects:
            if (effect.type == EffectType.OFFER_GOLD_REWARD
                    and state.current_room == RoomKind.BOSS and ascension >= 10):
                amount = max(0, effect.amount - 1)
                if amount == 0:
                    continue
                effect = replace(effect, amount=amount)
            result = _resolve_run_effect(
                result, effect, reward_source=f"encounter:{encounter_reward.key}")
            if (effect.type == EffectType.GAIN_RANDOM_RELIC_REWARDS
                    and state.current_room == RoomKind.ELITE
                    and ActKey.SAPPHIRE not in result.act_keys
                    and result.pending_relic_rewards):
                result = replace(result, pending_sapphire_key=True,
                                 pending_sapphire_relic_index=len(result.pending_relic_rewards) - 1)
    for relic in result.relics:
        for triggered in relic.triggered_effects:
            if triggered.trigger != Trigger.COMBAT_REWARD:
                continue
            if triggered.probability != 1.0:
                raise NotImplementedError("probabilistic potion rewards require run RNG")
            for effect in triggered.effects:
                if effect.type != EffectType.GAIN_RANDOM_POTIONS or effect.target != Target.SELF:
                    raise NotImplementedError("unsupported combat reward effect")
                for _ in range(effect.amount):
                    key, deck = draw_potion_key(result.potion_deck)
                    assert result.potion_catalog is not None
                    potion = potion_from_draw_key(result.potion_catalog, key)
                    result = replace(result, potion_deck=deck,
                                     pending_potion_rewards=result.pending_potion_rewards
                                     + (potion,))
    boss_rare_reward = (state.current_room == RoomKind.BOSS
                        and state.region in (RunRegion.EXORDIUM, RunRegion.CITY))
    prismatic_boss_rare = (boss_rare_reward and state.run_mode == RunMode.DAILY
                           and DailyModifier.PRISMATIC_SHARD in state.daily_modifiers)
    if boss_rare_sources is not None and not prismatic_boss_rare:
        raise ValueError("boss rare deck selection requires Prismatic Shard")
    if boss_rare_reward:
        result = _draw_boss_relic_choices(result)
        if prismatic_boss_rare:
            result, cards, sources = _draw_prismatic_rare_offer(
                result, boss_rare_sources)
            result = replace(result, pending_boss_card_options=cards,
                             pending_boss_card_preview_keys=_event_card_preview_keys(result, cards),
                             pending_boss_card_sources=sources)
        elif result.rare_reward_deck:
            cards, rare_deck = draw_rare_offer(result.rare_reward_deck, 3)
            result = replace(result, rare_reward_deck=rare_deck,
                             pending_boss_card_options=cards,
                             pending_boss_card_preview_keys=_event_card_preview_keys(result, cards))
    if state.current_room == RoomKind.BOSS:
        first_double_boss = (
            state.region == ASCENSION_DOUBLE_BOSS.region
            and state.ascension >= ASCENSION_DOUBLE_BOSS.minimum_ascension
            and state.bosses_defeated_in_region == 0)
        result = replace(result,
                         bosses_defeated_in_region=state.bosses_defeated_in_region + 1,
                         pending_second_boss=first_double_boss,
                         first_boss_encounter_key=(
                             combat.encounter_reward_key if first_double_boss
                             else state.first_boss_encounter_key))
    if state.pending_event_encounter is not None:
        result = _settle_daily_event_if_ready(result)
    return result
