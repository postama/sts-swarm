"""Immutable rules shared by the simulator and neural tensorization."""

from __future__ import annotations

from dataclasses import dataclass
from enum import IntEnum

from .card_rarity_catalog import RARITY_NAME_BY_KEY


ENERGY_CAP = 6


class EffectType(IntEnum):
    DEAL_DAMAGE = 1
    GAIN_BLOCK = 2
    HEAL = 3
    GAIN_ENERGY = 4
    DRAW_CARDS = 5
    LOSE_HP = 6
    PREVENT_DRAW = 7
    ADD_TO_DISCARD = 8
    APPLY_WEAK = 9
    APPLY_VULNERABLE = 10
    CLEAR_WEAK = 11
    CLEAR_VULNERABLE = 12
    GAIN_STRENGTH = 13
    GAIN_TEMP_STRENGTH = 14
    DOUBLE_STRENGTH = 15
    DOUBLE_BLOCK = 16
    GAIN_METALLICIZE = 17
    GAIN_BARRICADE = 18
    GAIN_DEMON_FORM = 19
    DEAL_DAMAGE_EQUAL_BLOCK = 20
    GAIN_BLOCK_PER_ATTACK_IN_HAND = 21
    GAIN_BLOCK_IF_LAST_DISCARD_COST_ZERO = 22
    GAIN_BLOCK_IF_NO_BLOCK = 23
    APPLY_POISON = 24
    MULTIPLY_POISON = 25
    GAIN_NOXIOUS_FUMES = 26
    INCREASE_HAND_SIZE = 27
    GAIN_DEXTERITY = 28
    REMOVE_BLOCK = 29
    GAIN_CARD_DAMAGE_BONUS = 30
    DEAL_DAMAGE_PER_ATTACK_PLAYED = 31
    DRAW_CARDS_IF_FIRST_PLAY = 32
    MULTIPLY_ENERGY = 33
    GAIN_DRAW_PER_TURN = 34
    CHANNEL_ORB = 35
    INCREASE_ORB_SLOTS = 36
    EVOKE_ORB = 37
    RECURSE_ORB = 38
    GAIN_ORB_PASSIVE_BONUS = 39
    GAIN_ORB_EVOKE_BONUS = 40
    APPLY_POWER = 41
    GAIN_ORB_TYPE_PASSIVE_BONUS = 42
    GAIN_ORB_TYPE_EVOKE_BONUS = 43
    REMOVE_ALL_ORBS = 44
    EVOKE_ALL_ORBS = 45
    GAIN_ENERGY_PER_TURN = 46
    GAIN_ORB_LOOP = 47
    GAIN_CURL_UP = 48
    GAIN_RITUAL = 49
    ADD_TO_DRAW_TOP = 50
    LOSE_BLOCK = 51
    EXHAUST_DRAWN_CARD_IF_ENERGY = 52
    EXHAUST_CHOSEN_CARDS = 53
    DRAW_PER_EXHAUST_CARD = 54
    EXHAUST_HAND = 55
    DEAL_DAMAGE_PER_HAND_EXHAUSTED = 56
    EXHAUST_NON_ATTACK_HAND = 57
    GAIN_BLOCK_PER_HAND_EXHAUSTED = 58
    DEAL_DAMAGE_EQUAL_EXHAUST_PILE = 59
    MOVE_CHOSEN_DISCARD_TO_DRAW_TOP = 60
    DEAL_DAMAGE_PER_ORB = 61
    MOVE_MATCHING_COST_DISCARD_TO_HAND = 62
    DRAW_PER_ORB_TYPE = 63
    MOVE_CHOSEN_DISCARD_TO_HAND = 64
    MOVE_TOP_DISCARD_IF_COST_TO_HAND = 65
    SET_HP_LOSS_CAP = 66
    CLEAR_HP_LOSS_CAP = 67
    DRAW_TO_HAND_SIZE = 68
    DISCARD_HAND_AND_DRAW = 69
    REROLL_DIE = 70
    SELECT_DIE_ROLL = 71
    ADJUST_DIE_UP = 72
    ADJUST_DIE_DOWN = 73
    GRANT_DIE_COPY_ANY = 74
    CLEAR_DIE_COPY_ANY = 75
    GRANT_DIE_COPY_TWO = 76
    CLEAR_DIE_COPY_TWO = 77
    GRANT_ATTACK_REPLAY = 78
    CLEAR_ATTACK_REPLAY = 79
    GRANT_ATTACK_TRIPLE = 80
    CLEAR_ATTACK_TRIPLE = 81
    EXHAUST_DRAW_PILE = 82
    GRANT_SKILL_REPLAY = 83
    CLEAR_SKILL_REPLAY = 84
    GAIN_ECHO_FORM = 85
    REFRESH_ECHO_FORM = 86
    DEFEAT_SELF = 87
    REMOVE_POWER = 88
    DRAW_ONE_GAIN_BLOCK_IF_SKILL = 89
    DISCARD_CHOSEN_HAND = 90
    EXHAUST_SELF_FROM_DISCARD = 91
    GAIN_ENERGY_IF_DISCARDED_THIS_TURN = 92
    DEAL_DAMAGE_PER_SKILL_IN_HAND = 93
    GAIN_BLOCK_IF_DISCARDED_THIS_TURN = 94
    GAIN_SHIV = 95
    GAIN_SHIV_DAMAGE_BONUS = 96
    PLAY_VIRTUAL_ATTACK = 97
    DISCARD_ANY_HAND = 98
    THROW_ALL_SHIVS = 99
    DRAW_THEN_DISCARD_CHOICE = 100
    GAIN_CHOSEN_RETAIN = 101
    DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT = 102
    MOVE_CHOSEN_HAND_TO_DRAW_TOP = 103
    SEARCH_DRAW_TO_HAND = 104
    SHUFFLE_DRAW_PILE = 105
    RETURN_CHOSEN_EXHAUST_TO_HAND = 106
    GAIN_TEMP_CHOSEN_RETAIN = 107
    GAIN_TEMP_RETAIN_ALL = 108
    EXHAUST_CHOSEN_CARD_FOR_COST_ENERGY = 109
    GAIN_BLOCK_RETENTION = 110
    GAIN_NEXT_ATTACK_STRENGTH = 111
    DEAL_DAMAGE_EQUAL_HAND_SIZE = 112
    GAIN_BLOCK_PER_ATTACKING_ENEMY = 113
    GAIN_ZERO_COST_ATTACK_DAMAGE_BONUS = 114
    GRANT_NEXT_CARD_FREE = 115
    GRANT_NEXT_ATTACK_FREE = 116
    MAKE_CURRENT_HAND_FREE = 117
    HEAL_TO_HP = 118
    GAIN_GOLD = 119
    PREVENT_GOLD_GAIN = 120
    SET_MAX_HP = 121
    GAIN_BLOCK_PER_CARD_IN_HAND = 122
    DEFEAT_ENEMY_IF_HP_AT_MOST = 123
    CHANGE_STANCE = 124
    GAIN_MIRACLES = 125
    DEAL_DAMAGE_PER_RESOURCE = 126
    GAIN_BLOCK_PER_RESOURCE = 127
    SCRY = 128
    PLAY_SCRIED_CARD = 129
    DISCARD_NON_RETAIN_HAND = 130
    MOVE_CHOSEN_DISCARD_TO_HAND_RETAIN = 131
    APPLY_TIMED_POWER = 132
    DRAW_AND_QUEUE_PLAY = 133
    GAIN_CARD_BLOCK_BONUS = 134
    CHOOSE_CARD_OPTION = 135
    PROC_POISON = 136
    LOSE_DEXTERITY = 137
    ESCAPE = 138
    SEARCH_DRAW_TO_PLAY_TWICE = 139
    REROLL_ENEMY_DIE = 140
    OFFER_MASTER_DECK_CARD_REMOVAL = 141
    REMOVE_MASTER_DECK_CARDS = 142
    GAIN_RANDOM_POTIONS = 143
    UPGRADE_MASTER_DECK_CARDS = 144
    UPGRADE_FIRST_MASTER_DECK_CARD = 145
    ENSURE_MIN_ORB_SLOTS = 146
    GAIN_RANDOM_CURSES = 147
    GAIN_RANDOM_RELIC_REWARDS = 148
    IGNORE_MAP_PATHS = 149
    OFFER_COURIER_PURCHASE = 150
    TELEPORT_TO_HIGHER_MAP_ROOM = 151
    OFFER_RARE_CARD_CHOICE = 152
    PLAY_COPY_LAST_CARD_AT_X_COST = 153
    OFFER_NORMAL_CARD_PACKS = 154
    TRANSFORM_MASTER_DECK_CARDS = 155
    OFFER_GOLD_REWARD = 156
    OFFER_MASTER_DECK_CARD_UPGRADE = 157
    ATTACH_CARD_TO_ENEMY = 158
    SUMMON_ENEMY = 159
    REDUCE_VULNERABLE = 160
    CLEAR_BLOCK = 161
    CLEAR_ALL_ENEMY_POWERS = 162
    RESOLVE_FACING_EFFECTS = 163
    LOSE_ENERGY = 164
    LOSE_GOLD = 165
    UPGRADE_RANDOM_MASTER_DECK_CARDS = 166
    GAIN_SPECIFIC_RELIC = 167
    REMOVE_ALL_MASTER_DECK_CURSES = 168
    GAIN_RANDOM_NORMAL_CARDS = 169
    OFFER_NORMAL_CARD_CHOICE = 170
    LOSE_GOLD_UP_TO = 171
    TAKE_NORMAL_DAMAGE = 172
    GAIN_RANDOM_RELIC = 173
    GAIN_ROTATING_CURSES = 174
    REMOVE_FIRST_TAGGED_CARD = 175
    DRAW_ROTATING_CURSE = 176
    OBTAIN_PENDING_CURSE = 177
    LOSE_ALL_GOLD = 178
    TAKE_NORMAL_DAMAGE_PER_MAX_HP = 179
    PAY_RELIC = 180
    OFFER_COLORLESS_CARD_PACKS = 181
    REMOVE_REVEALED_MASTER_DECK_CARD = 182
    HEAL_TO_MAX_HP = 183
    EXCHANGE_RELIC_FOR_GOLD = 184
    GAIN_RANDOM_RARE_CARDS = 185
    PAY_REVEALED_RELIC = 186
    PAY_RANDOM_RELIC = 187
    PAY_POTION = 188
    PAY_CHOSEN_RELIC = 189
    ROLL_EVENT_DIE = 190
    ROLL_EVENT_DIE_FACE = 191
    GAIN_SECOND_ROTATING_CURSE_REMOVE_FIRST = 192
    GAIN_RANDOM_COLORLESS_CARDS = 193
    REVEAL_RANDOM_COLORLESS_CARDS = 194
    ADD_TO_DRAW_RANDOM = 195
    GAIN_ACT_KEY = 196
    REVEAL_DUPLICATE_RANDOM_CARD = 197
    GAIN_DUPLICATE_RANDOM_CARD = 198
    GAIN_RANDOM_BOSS_RELIC = 199
    TRANSFORM_RANDOM_MASTER_DECK_CARDS = 200


class Target(IntEnum):
    SELF = 1
    ENEMY = 2
    PLAYER = 3
    ALL_ENEMIES = 4
    CHOSEN_ORB = 5
    ANY_PLAYER = 6
    OTHER_ENEMY = 7
    CHOSEN_ENEMY = 8
    ENEMY_ROW = 9
    OTHER_ENEMIES = 10
    SUMMONER = 11
    OTHER_ATTACKING_ENEMIES = 12
    ALL_PLAYERS = 13
    CHOSEN_ENEMY_ROW = 14


class Stance(IntEnum):
    NEUTRAL = 1
    WRATH = 2
    CALM = 3


@dataclass(frozen=True, slots=True)
class StanceRule:
    normal_attack_damage_bonus: int = 0
    end_turn_self_damage: int = 0
    exit_energy: int = 0


STANCE_RULES = {
    Stance.NEUTRAL: StanceRule(),
    Stance.WRATH: StanceRule(normal_attack_damage_bonus=1, end_turn_self_damage=1),
    Stance.CALM: StanceRule(exit_energy=2),
}


class DamageKind(IntEnum):
    NORMAL = 1
    THORNS = 2
    ZERO_HIT_STATUS_ONLY = 3


class Trigger(IntEnum):
    TURN_START = 1
    COMBAT_START = 2
    FIRST_TURN_START = 3
    VICTORY = 4
    END_TURN = 5
    EQUIP = 6
    PRE_BATTLE = 7
    ORB_PASSIVE = 8
    ORB_EVOKE = 9
    POWER_STACK = 10
    ENEMY_HIT_SURVIVE = 11
    ENEMY_TURN = 12
    ENEMY_TURN_END_AFTER_FIRST = 13
    CARD_EXHAUST = 14
    CARD_DRAW = 15
    POWER_CARD_PLAYED = 16
    RELIC_ACTIVATE = 17
    TURN_START_AFTER_DRAW = 18
    DIE_LOCK = 19
    DIE_MODIFY = 20
    DIE_ABILITY = 21
    DIE_COPY_USED = 22
    DIE_COPY_DECLINED = 23
    DIE_COPY_TWO_USED = 24
    DIE_COPY_TWO_DECLINED = 25
    ATTACK_REPLAY_USED = 26
    SKILL_REPLAY_USED = 27
    ENEMY_TURN_END = 28
    SKILL_CARD_PLAYED = 29
    ENEMY_HP_DAMAGE_DEALT = 30
    MANUAL_DISCARD = 31
    DISCARD_ACTION = 32
    PLAYER_FATAL_DAMAGE = 33
    PLAYER_NORMAL_ATTACK = 34
    DRAW_PILE_SHUFFLED = 35
    POWER_ACTIVATE = 36
    ATTACK_CARD_PLAYED = 37
    END_TURN_BEFORE_CARDS = 38
    ENEMY_DEBUFF_TOKENS_APPLIED = 39
    PLAYER_BLOCK_GAINED = 40
    PRE_VICTORY = 41
    STANCE_CHANGED = 42
    SCRY = 43
    SCRY_DISCARD = 44
    ENEMY_HP_LOST = 45
    CARD_PLAYED = 46
    ENEMY_DEFEATED = 47
    ENEMY_ESCAPE = 48
    ENEMY_NORMAL_DAMAGE_RECEIVED = 49
    ENEMY_NONLETHAL_NORMAL_HP_LOST = 50
    MASTER_DECK_CARD_REMOVED = 51
    CARD_OBTAIN_ATTEMPT = 52
    EVENT_ROOM_ENTERED = 53
    CAMPFIRE_REST = 54
    CAMPFIRE_SMITH = 55
    POTION_OBTAIN_ATTEMPT = 56
    COMBAT_REWARD = 57
    RUN_RELIC_ACTIVATE = 58
    RELIC_REWARDS_RESOLVED = 59
    ROUND_END = 60
    ALLY_DEFEATED = 61
    ATTACK_EFFECT_TARGETED_ENEMY = 62
    LETHAL_HP_LOSS = 62
    ENEMY_ATTACK_HP_LOST = 63
    ENEMY_BLOCK_BROKEN = 64
    PLAYER_FATAL_HP_LOSS = 65
    TURN_START_AFTER_INTENT = 65
    RELIC_OFFER_FOR_PURCHASE = 66
    COMBAT_END = 67
    EVENT_COMPLETED = 68
    ENEMY_DAMAGE_HP_LOST = 69


class Resource(IntEnum):
    ENERGY = 1
    EXHAUST_PILE_CARDS = 2
    HAND_CARDS_EXHAUSTED = 3
    DISCARD_PILE_CARDS = 4
    ORBS_IN_PLAY = 5
    ENEMY_POISON = 6
    TURN_NUMBER = 7
    ENEMY_HP = 8
    PLAYER_HP = 9
    HAND_CARDS = 10
    DIE_ROLL = 11
    DIE_ABILITY = 12
    ATTACK_REPLAYS = 13
    DRAW_PILE_CARDS = 14
    SKILL_REPLAYS = 15
    ECHO_FORM_USES = 16
    CARDS_DISCARDED_THIS_TURN = 17
    HAND_SKILL_CARDS = 18
    SHIVS = 19
    HAND_CARDS_DISCARDED = 20
    ENEMY_WEAK = 21
    ENEMY_INTENDED_HITS = 22
    POWERS_PLAYED_THIS_COMBAT = 23
    CARD_COST = 24
    PLAYER_BLOCK = 25
    PLAYER_STRENGTH = 26
    PLAYER_GOLD = 27
    ENEMIES_ATTACKING = 28
    ENEMY_DEBUFF_TOKENS = 29
    TRIGGER_USES_THIS_TURN = 30
    TRIGGER_USES_THIS_COMBAT = 31
    POWERS_PLAYED_THIS_TURN = 32
    PLAYER_MAX_HP = 33
    PLAYER_STANCE = 34
    STANCE_CHANGED_THIS_TURN = 35
    MIRACLES = 36
    PLAYER_DEXTERITY = 37
    ENEMY_STRENGTH = 38
    OUTGOING_NORMAL_DAMAGE = 39
    INCOMING_NORMAL_DAMAGE = 40
    ENEMY_BLOCK = 41
    CARD_PLAYS_REMAINING = 42
    ENEMY_PHASE = 43
    MASTER_DECK_CARDS = 44
    OWNED_RELICS = 45
    RUN_REGION = 46
    RUN_ROOM = 47
    RELIC_CHARGES = 48
    OWNED_POTIONS = 49
    POTION_CAPACITY = 50
    ORB_SLOTS = 51
    MAP_PATHS = 52
    RARE_REWARD_CARDS = 53
    CARDS_PLAYED_THIS_TURN = 54
    NORMAL_REWARD_CARDS = 55
    LIVING_ENEMIES = 56
    PLAYER_VULNERABLE = 57
    ENEMY_VULNERABLE = 58
    ENEMY_ROW = 59
    PLAYER_WEAK = 60
    CURSE_REWARD_CARDS = 61
    COLORLESS_REWARD_CARDS = 62
    RELIC_TRADE_VALUE = 63
    ACT_KEYS = 64
    CAMPFIRE_ACTIONS = 65
    RELIC_REWARD_OPTIONS = 66
    CARD_LIBRARY = 67
    RELIC_REWARD_DECK = 68
    BOSS_RELIC_REWARD_DECK = 69
    BOSS_ENCOUNTER_DECK = 70
    ASCENSION_LEVEL = 71
    SHOP_RELIC_OFFERS = 72
    PLAYER_POWERS_IN_PLAY = 73
    PLAYERS_IN_COMBAT = 74
    PLAYER_HP_LOST_THIS_TURN = 75
    TOTAL_ENEMY_POISON = 76
    PLAYER_HP_LOST_THIS_COMBAT = 77
    HAND_ATTACK_CARDS = 78
    PRINTED_CARD_COST = 79
    ATTACKS_PLAYED_THIS_TURN = 80


class BoardGameClass(IntEnum):
    IRONCLAD = 1
    SILENT = 2
    DEFECT = 3
    WATCHER = 4


class CardTag(IntEnum):
    STARTER_STRIKE = 1
    CLAW_2 = 2
    STARTER_DEFEND = 3
    BOARD_GAME_STATUS = 4
    SHIV = 5


class CardKind(IntEnum):
    ATTACK = 1
    SKILL = 2
    POWER = 3
    STATUS = 4
    CURSE = 5


class CardRarity(IntEnum):
    BASIC = 1
    COMMON = 2
    UNCOMMON = 3
    RARE = 4
    SPECIAL = 5
    CURSE = 6


class RunRegion(IntEnum):
    EXORDIUM = 1
    CITY = 2
    BEYOND = 3
    ENDING = 4


class RunMode(IntEnum):
    STANDARD = 1
    DAILY = 2


class DailyModifier(IntEnum):
    HEIRLOOM = 1
    ALLSTAR = 2
    SPECIALIZED = 3
    DRAFT = 4
    SEALED_DECK = 5
    SHINY = 6
    CURSED = 7
    TERMINAL = 8
    NIGHT_TERRORS = 9
    DEADLY_EVENTS = 10
    INSANITY = 11
    TRANSFORMED = 12
    VINTAGE = 13
    UNCERTAIN_FUTURE = 14
    PRISMATIC_SHARD = 15


class ActKey(IntEnum):
    RUBY = 1
    SAPPHIRE = 2
    EMERALD = 3


class RoomKind(IntEnum):
    COMBAT = 1
    EVENT = 2
    SHOP = 3
    CAMPFIRE = 4
    TREASURE = 5
    BOSS = 6
    ELITE = 7


@dataclass(frozen=True, slots=True)
class Effect:
    type: EffectType
    amount: int
    target: Target
    card: CardDefinition | None = None
    orb: OrbDefinition | None = None
    power: PowerDefinition | None = None
    strength_multiplier: int = 1
    bonus_if_enemy_full_hp: int = 0
    bonus_per_strike_in_hand: int = 0
    required_card_tag: CardTag | None = None
    required_selected_card_rarity: CardRarity | None = None
    required_event_die_success: bool | None = None
    skip_if_potion_obtain_prevented: bool = False
    requires_purgeable_master_deck_card: bool = False
    allowed_card_rarities: tuple[CardRarity, ...] = ()
    include_purgeable_curses: bool = False
    bonus_if_last_discard_cost_zero: int = 0
    min_orbs: int = 0
    bonus_per_power_played: int = 0
    per_orb_effects: tuple[Effect, ...] = ()
    x_repeat_per_energy: int = 0
    x_bonus_repeats: int = 0
    x_amount_per_energy: int = 0
    damage_kind: DamageKind = DamageKind.NORMAL
    max_hand_size: int | None = None
    min_chosen_cards: int = 0
    snapshot_before_effects: bool = False
    max_enemy_roll: int | None = None
    min_enemy_roll: int | None = None
    bonus_per_orb: int = 0
    extra_orb_hits: int = 0
    max_attacks_in_hand: int | None = None
    bonus_if_enemy_poisoned: int = 0
    bonus_on_first_turn: int = 0
    requires_enemy_dead: bool = False
    requires_previous_damage_kill: bool = False
    excludes_minion: bool = False
    extra_skill_hits: int = 0
    min_shivs: int = 0
    bonus_if_shivs: int = 0
    per_hand_discard: int = 0
    bonus_per_enemy_weak: int = 0
    bonus_per_enemy_poison: int = 0
    requires_retained_last_turn: bool = False
    bonus_if_retained_last_turn: int = 0
    bonus_per_retain_in_hand: int = 0
    make_moved_card_free: bool = False
    requires_nonempty_hand_before_effects: bool = False
    min_player_gold: int | None = None
    bonus_if_player_gold: int = 0
    gain_block_equal_enemy_hp_lost: bool = False
    stance: Stance | None = None
    requires_stance: Stance | None = None
    excludes_stance: Stance | None = None
    requires_stance_changed_this_turn: bool = False
    scaling_resource: Resource | None = None
    bonus_per_resource_unit: int = 0
    repeat_resource: Resource | None = None
    exhaust_queued_played: bool = False
    sequential_queued_play: bool = False
    options: tuple[CardDefinition, ...] = ()
    ignore_card_dexterity: bool = False
    ignore_strength_cap: bool = False
    required_card_kind: CardKind | None = None
    enemy: EnemyDefinition | None = None
    max_living_summons: int | None = None
    enemy_options: tuple[EnemyDefinition, ...] = ()
    summon_pool: str | None = None
    summon_slot_group: str | None = None
    on_summon_effects: tuple[Effect, ...] = ()
    hidden_summoned_enemy: bool = False
    requires_enemy_attacking: bool = False
    required_living_enemy_index: int | None = None
    zero_hit_attack_status: bool = False
    reuse_previous_row_target: bool = False
    relic: RelicDefinition | None = None
    reward_character: BoardGameClass | None = None
    excludes_character: BoardGameClass | None = None
    act_key: ActKey | None = None
    must_choose: bool = False

    def __post_init__(self) -> None:
        if (self.excludes_character is not None
                and not isinstance(self.excludes_character, BoardGameClass)):
            raise ValueError("excluded character must be a BoardGameClass")
        if self.amount < 0 and not (
                self.type in (EffectType.GAIN_ORB_PASSIVE_BONUS,
                              EffectType.GAIN_ORB_EVOKE_BONUS)
                or (self.type == EffectType.APPLY_POWER
                    and self.power is not None
                    and self.power.min_stacks is not None)):
            raise ValueError("effect amount must be nonnegative")
        if (self.type == EffectType.GAIN_ACT_KEY and
                (self.amount != 1 or self.target != Target.SELF
                 or not isinstance(self.act_key, ActKey))):
            raise ValueError("Act key gain requires one self-targeted typed key")
        if self.type != EffectType.GAIN_ACT_KEY and self.act_key is not None:
            raise ValueError("Act key is only valid for an Act key gain")
        if (self.required_selected_card_rarity is not None
                and not isinstance(self.required_selected_card_rarity, CardRarity)):
            raise ValueError("selected-card rarity must be a CardRarity")
        if (self.required_event_die_success is not None
                and type(self.required_event_die_success) is not bool):
            raise ValueError("event die outcome condition must be boolean")
        if (type(self.skip_if_potion_obtain_prevented) is not bool
                or (self.skip_if_potion_obtain_prevented
                    and self.type != EffectType.GAIN_RANDOM_POTIONS)):
            raise ValueError("potion prevention condition requires a potion gain")
        if (type(self.allowed_card_rarities) is not tuple
                or (self.allowed_card_rarities
                    and (self.type != EffectType.REMOVE_MASTER_DECK_CARDS
                         or any(not isinstance(rarity, CardRarity)
                                for rarity in self.allowed_card_rarities)
                         or len(set(self.allowed_card_rarities)) != len(self.allowed_card_rarities)))):
            raise ValueError("card rarity filter requires distinct removal rarities")
        if (type(self.include_purgeable_curses) is not bool
                or (self.include_purgeable_curses
                    and self.type != EffectType.TRANSFORM_MASTER_DECK_CARDS)):
            raise ValueError("Curse inclusion requires a master-deck transform")
        if (self.zero_hit_attack_status
                and not (self.type in (EffectType.DEAL_DAMAGE,
                                       EffectType.DEAL_DAMAGE_PER_ORB,
                                       EffectType.DEAL_DAMAGE_PER_RESOURCE)
                         and (self.target in (Target.ENEMY, Target.ALL_ENEMIES)
                              or (self.type == EffectType.DEAL_DAMAGE_PER_ORB
                                  and self.target in (Target.ENEMY_ROW,
                                                      Target.CHOSEN_ENEMY_ROW)))
                         and (self.x_repeat_per_energy
                              or self.type in (EffectType.DEAL_DAMAGE_PER_ORB,
                                               EffectType.DEAL_DAMAGE_PER_RESOURCE)))):
            raise ValueError("zero-hit attack status requires variable damage hits")
        if self.reuse_previous_row_target and self.target != Target.CHOSEN_ENEMY_ROW:
            raise ValueError("reused row target requires a chosen enemy row")
        if self.damage_kind == DamageKind.ZERO_HIT_STATUS_ONLY:
            raise ValueError("zero-hit status is a synthetic damage event")
        if (self.required_living_enemy_index is not None
                and (self.required_living_enemy_index < 0
                     or self.type != EffectType.CHOOSE_CARD_OPTION)):
            raise ValueError("living enemy requirement needs a card choice")
        if (self.type == EffectType.RESOLVE_FACING_EFFECTS
                and self.target != Target.SELF):
            raise ValueError("facing choice must target self")
        if (self.type == EffectType.LOSE_ENERGY
                and (self.target != Target.SELF or self.amount < 1)):
            raise ValueError("Energy loss requires positive self amount")
        if (self.type == EffectType.CLEAR_BLOCK and
                (self.amount != 0 or self.target not in
                 (Target.SELF, Target.PLAYER, Target.ENEMY))):
            raise ValueError("Block clearing requires zero amount and a combatant")
        if (self.type == EffectType.CLEAR_ALL_ENEMY_POWERS and
                (self.amount != 0 or self.target != Target.ENEMY)):
            raise ValueError("enemy power clearing requires zero amount and enemy target")
        if (self.type == EffectType.REDUCE_VULNERABLE
                and (self.amount < 1 or self.target != Target.PLAYER)):
            raise ValueError("Vulnerable reduction requires positive player amount")
        if (self.target == Target.OTHER_ATTACKING_ENEMIES
                and self.type != EffectType.APPLY_POWER):
            raise ValueError("attacking-ally target requires a power")
        invalid_summon = (
            self.amount < 1 or self.target != Target.SELF
            or bool(self.enemy is not None) == bool(self.enemy_options)
            or (self.max_living_summons is not None
                and self.max_living_summons < 1)
            or (self.summon_pool is not None
                and (not self.summon_pool or not self.enemy_options))
            or (self.summon_slot_group is not None
                and (not self.summon_slot_group or not self.enemy_options
                     or self.summon_pool is not None
                     or self.max_living_summons is not None
                     or self.amount > len(self.enemy_options)))
        )
        if self.type == EffectType.SUMMON_ENEMY and invalid_summon:
            raise ValueError("summon requires enemy, count, and positive live limit")
        if (type(self.on_summon_effects) is not tuple
                or any(not isinstance(nested, Effect)
                       for nested in self.on_summon_effects)
                or (self.on_summon_effects
                    and self.type != EffectType.SUMMON_ENEMY)):
            raise ValueError("on-summon effects require a summon effect")
        if (type(self.hidden_summoned_enemy) is not bool
                or (self.hidden_summoned_enemy
                    and self.type != EffectType.SUMMON_ENEMY)):
            raise ValueError("hidden summoned enemy requires a summon effect")
        if (self.type != EffectType.SUMMON_ENEMY
                and (self.enemy is not None or self.max_living_summons is not None
                     or self.enemy_options or self.summon_pool is not None
                     or self.summon_slot_group is not None)):
            raise ValueError("summoned enemy and live limit require a summon effect")
        if (self.type == EffectType.ATTACH_CARD_TO_ENEMY
                and (self.amount <= 0 or self.target != Target.ENEMY
                     or self.power is None)):
            raise ValueError("card attachment requires damage, enemy target, and power")
        if (self.target == Target.ENEMY_ROW
                and self.type not in (EffectType.DEAL_DAMAGE,
                                      EffectType.DEAL_DAMAGE_PER_ORB,
                                      EffectType.APPLY_POISON,
                                      EffectType.APPLY_WEAK, EffectType.APPLY_VULNERABLE)):
            raise ValueError("enemy-row target requires damage or an enemy token")
        if (self.target == Target.CHOSEN_ENEMY_ROW
                and self.type not in (EffectType.DEAL_DAMAGE,
                                      EffectType.DEAL_DAMAGE_PER_ORB,
                                      EffectType.APPLY_POISON,
                                      EffectType.APPLY_WEAK, EffectType.APPLY_VULNERABLE)):
            raise ValueError("chosen enemy-row target requires damage or an enemy token")
        if (self.target == Target.OTHER_ENEMY
                and self.type != EffectType.DEAL_DAMAGE):
            raise ValueError("other-enemy target requires damage")
        if (self.target == Target.SUMMONER
                and self.type not in (EffectType.GAIN_BLOCK, EffectType.HEAL,
                                      EffectType.GAIN_STRENGTH)):
            raise ValueError("summoner target requires Block, healing, or Strength")
        if (self.target == Target.CHOSEN_ENEMY
                and self.type not in (EffectType.APPLY_POISON,
                                      EffectType.APPLY_WEAK,
                                      EffectType.APPLY_VULNERABLE,
                                      EffectType.DEAL_DAMAGE,
                                      EffectType.PLAY_VIRTUAL_ATTACK,
                                      EffectType.THROW_ALL_SHIVS)):
            raise ValueError("chosen-enemy target requires an enemy effect")
        if (self.type == EffectType.ENSURE_MIN_ORB_SLOTS
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("minimum Orb slots require a positive self target")
        if (self.type == EffectType.GAIN_RANDOM_POTIONS
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("random potion gain requires a positive self-targeted count")
        if (self.type == EffectType.GAIN_RANDOM_CURSES
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("random Curse gain requires a positive self-targeted count")
        if (self.type == EffectType.GAIN_SECOND_ROTATING_CURSE_REMOVE_FIRST
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("second rotating Curse gain requires one self-targeted card")
        if (self.type == EffectType.GAIN_ROTATING_CURSES
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("rotating Curse gain requires a positive self-targeted count")
        if (self.type in (EffectType.DRAW_ROTATING_CURSE,
                          EffectType.OBTAIN_PENDING_CURSE)
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("pending Curse steps require one self-targeted card")
        if (self.type == EffectType.GAIN_RANDOM_RELIC_REWARDS
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("random relic rewards require a positive self-targeted count")
        if (self.type == EffectType.GAIN_RANDOM_RELIC
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("random relic gain requires one self-targeted relic")
        if (self.type == EffectType.GAIN_RANDOM_BOSS_RELIC
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("random Boss relic gain requires one self-targeted relic")
        if (self.type == EffectType.PAY_REVEALED_RELIC
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("revealed relic payment requires one self-targeted relic")
        if (self.type == EffectType.PAY_RANDOM_RELIC
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("random relic payment requires one self-targeted relic")
        if (self.type == EffectType.PAY_POTION
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("potion payment requires one self-targeted potion")
        if (self.type == EffectType.PAY_CHOSEN_RELIC
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("chosen relic payment requires one self-targeted relic")
        if (self.type == EffectType.ROLL_EVENT_DIE
                and (self.amount != 4 or self.target != Target.SELF)):
            raise ValueError("event die uses a self-targeted 4-through-6 success")
        if (self.type == EffectType.ROLL_EVENT_DIE_FACE
                and (self.amount != 6 or self.target != Target.SELF)):
            raise ValueError("event die face requires six faces and self target")
        if (self.type == EffectType.GAIN_RANDOM_NORMAL_CARDS
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("random normal card gain requires a positive self-targeted count")
        if (self.type == EffectType.GAIN_RANDOM_COLORLESS_CARDS
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("random colorless card gain requires a positive self-targeted count")
        if (self.type == EffectType.REVEAL_RANDOM_COLORLESS_CARDS
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("random colorless card reveal requires a positive self-targeted count")
        if (self.type == EffectType.REVEAL_DUPLICATE_RANDOM_CARD
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("duplicate random card reveal requires a positive self-targeted count")
        if (self.type == EffectType.GAIN_DUPLICATE_RANDOM_CARD
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("duplicate random card gain requires a positive self-targeted count")
        if (self.type == EffectType.GAIN_RANDOM_RARE_CARDS
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("random rare card gain requires a positive self-targeted count")
        if (self.type == EffectType.OFFER_NORMAL_CARD_CHOICE
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("normal card choice requires a positive self-targeted count")
        if (self.reward_character is not None
                and (self.type != EffectType.OFFER_NORMAL_CARD_CHOICE
                     or not isinstance(self.reward_character, BoardGameClass))):
            raise ValueError("reward character requires a normal card choice")
        if (self.type == EffectType.GAIN_SPECIFIC_RELIC
                and (self.amount != 1 or self.target != Target.SELF
                     or self.relic is None)):
            raise ValueError("specific relic gain requires one self-targeted relic")
        if ((self.type != EffectType.GAIN_SPECIFIC_RELIC and self.relic is not None)
                or (self.relic is not None
                    and not isinstance(self.relic, RelicDefinition))):
            raise ValueError("relic is allowed only for a specific relic gain")
        if (self.type == EffectType.IGNORE_MAP_PATHS
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("path override requires one self-targeted effect")
        if (self.type == EffectType.OFFER_COURIER_PURCHASE
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("Courier purchase requires one self-targeted offer")
        if (self.type == EffectType.TELEPORT_TO_HIGHER_MAP_ROOM
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("map teleport requires one self-targeted effect")
        if (self.type == EffectType.OFFER_RARE_CARD_CHOICE
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("rare card offer needs a positive self-targeted count")
        if self.must_choose and self.type != EffectType.OFFER_RARE_CARD_CHOICE:
            raise ValueError("mandatory choice requires a rare card offer")
        if (self.type == EffectType.OFFER_NORMAL_CARD_PACKS
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("normal card packs need a positive self-targeted count")
        if (self.type == EffectType.PLAY_COPY_LAST_CARD_AT_X_COST
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("played-card copy requires one self-targeted card")
        if (self.type == EffectType.OFFER_MASTER_DECK_CARD_REMOVAL
                and (self.amount != 1 or self.target != Target.SELF)):
            raise ValueError("optional master-deck removal offers one card")
        if (self.type == EffectType.REMOVE_MASTER_DECK_CARDS
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("master-deck removal needs a positive count and self target")
        if (self.type == EffectType.REMOVE_ALL_MASTER_DECK_CURSES
                and (self.amount != 0 or self.target != Target.SELF)):
            raise ValueError("Curse cleanse requires zero amount and self target")
        if (self.type == EffectType.REMOVE_FIRST_TAGGED_CARD
                and (self.amount != 1 or self.target != Target.SELF
                     or not isinstance(self.required_card_tag, CardTag))):
            raise ValueError("first tagged removal requires one self-targeted card tag")
        if (self.type in (EffectType.TRANSFORM_MASTER_DECK_CARDS,
                          EffectType.TRANSFORM_RANDOM_MASTER_DECK_CARDS)
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("master-deck transform needs a positive count and self target")
        if (self.type == EffectType.OFFER_GOLD_REWARD
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("gold reward needs a positive self-targeted amount")
        if (self.type == EffectType.OFFER_MASTER_DECK_CARD_UPGRADE
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("card upgrade reward needs a positive self-targeted count")
        if (self.type == EffectType.UPGRADE_MASTER_DECK_CARDS
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("master-deck upgrade needs a positive count and self target")
        if (self.type == EffectType.UPGRADE_RANDOM_MASTER_DECK_CARDS
                and (self.amount < 1 or self.target != Target.SELF)):
            raise ValueError("random master-deck upgrade needs a positive count and self target")
        if (self.type == EffectType.UPGRADE_FIRST_MASTER_DECK_CARD
                and (self.amount != 1 or self.target != Target.SELF
                     or self.required_card_tag is None)):
            raise ValueError("first master-deck upgrade needs one tagged self target")
        if (self.required_card_kind is not None
                and (self.type != EffectType.UPGRADE_MASTER_DECK_CARDS
                     or self.required_card_kind not in (CardKind.ATTACK, CardKind.SKILL))):
            raise ValueError("card-kind filter requires an Attack or Skill deck upgrade")
        if self.ignore_card_dexterity and (
                self.type != EffectType.GAIN_BLOCK
                or self.target not in (Target.SELF, Target.PLAYER,
                                       Target.ANY_PLAYER)):
            raise ValueError("Dexterity bypass requires player Block")
        if self.ignore_strength_cap and (
                self.type != EffectType.GAIN_STRENGTH
                or self.target not in (Target.SELF, Target.ENEMY)):
            raise ValueError("uncapped Strength requires a Strength gain")
        if self.type == EffectType.PROC_POISON and (
                self.amount != 0 or self.target not in (Target.ENEMY, Target.ALL_ENEMIES)):
            raise ValueError("Poison proc requires zero amount and enemy target")
        if self.type == EffectType.LOSE_DEXTERITY and self.target != Target.SELF:
            raise ValueError("Dexterity loss requires self target")
        if self.type == EffectType.CHOOSE_CARD_OPTION:
            if (not self.options or self.amount or self.target != Target.SELF
                    or any(option.playable for option in self.options)):
                raise ValueError("card choice needs unplayable options and self target")
        elif self.options:
            raise ValueError("options require a card-choice effect")
        if ((self.type in (EffectType.DEAL_DAMAGE_PER_RESOURCE,
                          EffectType.GAIN_BLOCK_PER_RESOURCE)) !=
                (self.repeat_resource is not None)):
            raise ValueError("resource-repeat effects require a repeat resource")
        if (self.repeat_resource is not None
                and (self.repeat_resource not in (Resource.MIRACLES, Resource.SHIVS,
                                                  Resource.ENERGY, Resource.ENEMY_POISON,
                                                  Resource.PLAYER_BLOCK, Resource.HAND_CARDS)
                     or (self.type == EffectType.DEAL_DAMAGE_PER_RESOURCE
                         and self.target not in (Target.ENEMY, Target.ALL_ENEMIES))
                     or (self.type == EffectType.GAIN_BLOCK_PER_RESOURCE
                         and self.target != Target.SELF))):
            raise ValueError("resource-repeat effect requires a supported resource and target")
        damage_scaled = (self.type == EffectType.DEAL_DAMAGE
                         and self.target in (Target.ENEMY, Target.ALL_ENEMIES)
                         and self.scaling_resource in (
                             Resource.MIRACLES, Resource.SHIVS, Resource.ENERGY,
                             Resource.ENEMY_POISON, Resource.PLAYER_BLOCK,
                             Resource.HAND_CARDS))
        strength_scaled = (self.type == EffectType.GAIN_STRENGTH
                           and self.target == Target.ENEMY
                           and self.scaling_resource in (
                               Resource.POWERS_PLAYED_THIS_COMBAT,
                               Resource.PLAYER_POWERS_IN_PLAY))
        per_player_scaled = (self.type in (EffectType.GAIN_BLOCK,
                                           EffectType.HEAL)
                             and self.target == Target.ENEMY
                             and self.scaling_resource ==
                             Resource.PLAYERS_IN_COMBAT)
        if ((self.scaling_resource is None) != (self.bonus_per_resource_unit == 0)
                or self.bonus_per_resource_unit < 0
                or (self.scaling_resource is not None
                    and not (damage_scaled or strength_scaled
                             or per_player_scaled))):
            raise ValueError("resource scaling requires supported damage or enemy Strength")
        if self.type == EffectType.GAIN_MIRACLES and self.target != Target.SELF:
            raise ValueError("Miracle gain requires self target")
        if self.type == EffectType.SCRY and self.target != Target.SELF:
            raise ValueError("Scry requires self target")
        if (self.bonus_if_retained_last_turn < 0 or
                (self.bonus_if_retained_last_turn and
                 (self.type != EffectType.DEAL_DAMAGE or
                  self.target not in (Target.ENEMY, Target.ALL_ENEMIES)))):
            raise ValueError("retained-card bonus requires enemy damage")
        if (self.bonus_per_retain_in_hand < 0 or
                (self.bonus_per_retain_in_hand and
                 (self.type != EffectType.DEAL_DAMAGE or
                  self.target not in (Target.ENEMY, Target.ALL_ENEMIES)))):
            raise ValueError("Retain-hand bonus requires enemy damage")
        if self.type == EffectType.CHANGE_STANCE:
            if self.amount != 0 or self.target != Target.SELF or self.stance is None:
                raise ValueError("stance change requires zero amount, self target, and stance")
        elif self.stance is not None:
            raise ValueError("stance target requires a stance-change effect")
        if (self.requires_stance is not None and self.excludes_stance is not None
                and self.requires_stance == self.excludes_stance):
            raise ValueError("an effect cannot require and exclude the same stance")
        if (self.gain_block_equal_enemy_hp_lost
                and (self.type != EffectType.DEAL_DAMAGE or self.target != Target.ENEMY)):
            raise ValueError("damage-to-Block requires damage to one enemy")
        if self.type == EffectType.GAIN_GOLD and self.target != Target.SELF:
            raise ValueError("Gold gain requires self target")
        if (self.type == EffectType.LOSE_GOLD
                and (self.target != Target.SELF or self.amount <= 0)):
            raise ValueError("Gold payment requires positive self amount")
        if (self.requires_purgeable_master_deck_card
                and self.type != EffectType.LOSE_GOLD):
            raise ValueError("purgeable-card payment condition requires Gold loss")
        if (self.type == EffectType.LOSE_GOLD_UP_TO
                and (self.target != Target.SELF or self.amount <= 0)):
            raise ValueError("capped Gold loss requires positive self amount")
        if (self.type == EffectType.LOSE_ALL_GOLD
                and (self.target != Target.SELF or self.amount != 0)):
            raise ValueError("all-Gold loss requires zero amount and self target")
        if (self.type == EffectType.TAKE_NORMAL_DAMAGE
                and (self.target != Target.SELF or self.amount <= 0
                     or self.damage_kind != DamageKind.NORMAL)):
            raise ValueError("run damage requires positive normal self damage")
        if (self.type == EffectType.TAKE_NORMAL_DAMAGE_PER_MAX_HP
                and (self.target != Target.SELF or self.amount <= 0
                     or self.damage_kind != DamageKind.NORMAL)):
            raise ValueError("scaled run damage requires a positive HP divisor")
        if (self.type == EffectType.PAY_RELIC
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("relic payment requires one self relic")
        if (self.type == EffectType.OFFER_COLORLESS_CARD_PACKS
                and (self.target != Target.SELF or self.amount <= 0)):
            raise ValueError("colorless rewards require a positive pack count")
        if (self.type == EffectType.REMOVE_REVEALED_MASTER_DECK_CARD
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("revealed card removal requires one self card")
        if (self.type == EffectType.HEAL_TO_MAX_HP
                and (self.target != Target.SELF or self.amount != 0)):
            raise ValueError("full healing requires zero amount and self target")
        if (self.type == EffectType.EXCHANGE_RELIC_FOR_GOLD
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("relic exchange requires one self relic")
        if (self.type == EffectType.REROLL_ENEMY_DIE
                and (self.amount != 0 or self.target != Target.ENEMY)):
            raise ValueError("enemy die reroll requires zero amount and enemy target")
        if (self.type == EffectType.SET_MAX_HP
                and (self.amount <= 0 or self.target != Target.SELF)):
            raise ValueError("maximum HP setting requires positive amount and self target")
        if (self.type == EffectType.GAIN_BLOCK_PER_CARD_IN_HAND
                and (self.amount <= 0 or self.target != Target.SELF)):
            raise ValueError("per-card Block requires positive amount and self target")
        if (self.type == EffectType.DEFEAT_ENEMY_IF_HP_AT_MOST
                and (self.amount <= 0 or self.target != Target.ENEMY)):
            raise ValueError("enemy HP threshold defeat requires positive amount and enemy target")
        if (self.type == EffectType.PREVENT_GOLD_GAIN
                and (self.amount != 0 or self.target != Target.SELF)):
            raise ValueError("Gold gain prevention requires zero amount and self target")
        if (self.type == EffectType.MAKE_CURRENT_HAND_FREE
                and (self.amount != 0 or self.target != Target.SELF)):
            raise ValueError("current-hand cost waiver requires zero amount and self target")
        if ((self.min_player_gold is None) != (self.bonus_if_player_gold == 0)
                or (self.min_player_gold is not None and self.min_player_gold < 0)
                or self.bonus_if_player_gold < 0
                or (self.min_player_gold is not None and
                    (self.type != EffectType.DEAL_DAMAGE or
                     self.target not in (Target.ENEMY, Target.ALL_ENEMIES)))):
            raise ValueError("Gold damage bonus requires a threshold and enemy damage")
        if (self.type == EffectType.DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT
                and self.target not in (Target.ENEMY, Target.ALL_ENEMIES)):
            raise ValueError("intent-hit damage requires an enemy target")
        if (self.type == EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE
                and self.target not in (Target.ENEMY, Target.ALL_ENEMIES)):
            raise ValueError("hand-size damage requires an enemy target")
        if (self.type == EffectType.GAIN_BLOCK_PER_ATTACKING_ENEMY
                and self.target != Target.SELF):
            raise ValueError("attacking-enemy Block requires a self target")
        if (self.type == EffectType.GAIN_ZERO_COST_ATTACK_DAMAGE_BONUS
                and (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("zero-cost Attack bonus requires a positive self target amount")
        if (self.type == EffectType.GRANT_NEXT_CARD_FREE
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("next-card cost waiver requires one self-targeted use")
        if (self.type == EffectType.GRANT_NEXT_ATTACK_FREE
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("next-Attack cost waiver requires one self-targeted use")
        if (min(self.bonus_per_enemy_weak, self.bonus_per_enemy_poison) < 0 or
                ((self.bonus_per_enemy_weak or self.bonus_per_enemy_poison)
                 and (self.type != EffectType.DEAL_DAMAGE or
                      self.target not in (Target.ENEMY, Target.ALL_ENEMIES)))):
            raise ValueError("enemy status scaling requires damage to enemies")
        if self.min_shivs < 0:
            raise ValueError("minimum Shiv count must be nonnegative")
        if (self.per_hand_discard < 0 or
                (self.per_hand_discard and self.type not in
                 (EffectType.GAIN_SHIV, EffectType.GAIN_ENERGY))):
            raise ValueError("discard scaling requires a Shiv or Energy gain")
        if (self.type == EffectType.DISCARD_ANY_HAND and
                (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("chosen hand discard requires a positive self-targeted limit")
        if (self.type == EffectType.EXHAUST_CHOSEN_CARD_FOR_COST_ENERGY and
                (self.target != Target.SELF or self.amount != 1 or
                 self.min_chosen_cards != 1)):
            raise ValueError("cost-energy exhaust requires one chosen hand card")
        if (self.type == EffectType.DRAW_THEN_DISCARD_CHOICE and
                (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("draw-then-discard requires positive self-targeted repeats")
        if (self.type in (EffectType.GAIN_CHOSEN_RETAIN,
                          EffectType.GAIN_TEMP_CHOSEN_RETAIN) and
                (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("chosen retain requires a positive self-targeted limit")
        if (self.type == EffectType.GAIN_TEMP_RETAIN_ALL
                and (self.target != Target.SELF or self.amount != 0)):
            raise ValueError("retain-all requires zero amount and self target")
        if (self.type == EffectType.GAIN_BLOCK_RETENTION
                and (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("Block retention requires a positive self-targeted duration")
        if (self.type == EffectType.GAIN_NEXT_ATTACK_STRENGTH
                and (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("next-Attack Strength requires a positive self-targeted amount")
        if (self.bonus_if_shivs < 0 or
                (self.bonus_if_shivs and
                 (self.type != EffectType.DEAL_DAMAGE or
                  self.target not in (Target.ENEMY, Target.ALL_ENEMIES)))):
            raise ValueError("Shiv bonus requires damage to enemies")
        if self.min_orbs < 0:
            raise ValueError("minimum orb count must be nonnegative")
        if self.bonus_per_power_played < 0:
            raise ValueError("Power-play bonus must be nonnegative")
        if (self.bonus_if_enemy_poisoned < 0 or
                (self.bonus_if_enemy_poisoned and
                 (self.type != EffectType.DEAL_DAMAGE or
                  self.target not in (Target.ENEMY, Target.ALL_ENEMIES)))):
            raise ValueError("Poison bonus requires damage to enemies")
        if (self.bonus_on_first_turn < 0 or
                (self.bonus_on_first_turn and
                 (self.type != EffectType.DEAL_DAMAGE or
                  self.target not in (Target.ENEMY, Target.ALL_ENEMIES,
                                      Target.CHOSEN_ENEMY_ROW,
                                      Target.ENEMY_ROW)))):
            raise ValueError("first-turn bonus requires damage to enemies")
        if self.bonus_per_orb < 0 or (self.bonus_per_orb and
                                      (self.type != EffectType.GAIN_BLOCK or
                                       self.target not in (Target.SELF, Target.ANY_PLAYER))):
            raise ValueError("orb-count bonus requires player-targeted Block")
        if self.extra_orb_hits < 0 or (self.extra_orb_hits and
                                      self.type != EffectType.DEAL_DAMAGE_PER_ORB):
            raise ValueError("extra Orb hits require Orb-scaled damage")
        if self.extra_skill_hits < 0 or (self.extra_skill_hits and
                                        self.type != EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND):
            raise ValueError("extra Skill hits require Skill-scaled damage")
        if min(self.x_repeat_per_energy, self.x_bonus_repeats, self.x_amount_per_energy) < 0:
            raise ValueError("X scaling must be nonnegative")
        if self.x_bonus_repeats and not self.x_repeat_per_energy:
            raise ValueError("X bonus requires repetition per Energy")
        if self.max_hand_size is not None and self.max_hand_size < 0:
            raise ValueError("maximum hand size must be nonnegative")
        if self.max_attacks_in_hand is not None and self.max_attacks_in_hand < 0:
            raise ValueError("maximum Attacks in hand must be nonnegative")
        if self.requires_enemy_dead and self.type != EffectType.GAIN_ENERGY:
            raise ValueError("enemy defeat condition requires an Energy gain")
        if self.requires_previous_damage_kill and (
                self.type not in (EffectType.GAIN_ENERGY, EffectType.GAIN_STRENGTH)
                or self.target != Target.SELF):
            raise ValueError("damage kill reward requires self Energy or Strength gain")
        if self.excludes_minion and not self.requires_previous_damage_kill:
            raise ValueError("Minion exclusion requires damage kill reward")
        if self.type == EffectType.SET_HP_LOSS_CAP and (self.target != Target.SELF or self.amount == 0):
            raise ValueError("HP-loss cap requires a positive self-targeted amount")
        if self.type == EffectType.CLEAR_HP_LOSS_CAP and (self.target != Target.SELF or self.amount != 0):
            raise ValueError("HP-loss cap removal requires zero amount and self target")
        if self.type == EffectType.HEAL_TO_HP and (self.target != Target.SELF or self.amount <= 0):
            raise ValueError("healing to HP requires a positive self-targeted amount")
        if self.type == EffectType.ESCAPE and (self.target != Target.ENEMY or self.amount != 0):
            raise ValueError("enemy escape requires zero amount and enemy target")
        if self.max_enemy_roll is not None and not 1 <= self.max_enemy_roll <= 6:
            raise ValueError("maximum enemy die roll must be in 1..6")
        if self.min_enemy_roll is not None and not 1 <= self.min_enemy_roll <= 6:
            raise ValueError("minimum enemy die roll must be in 1..6")
        if (self.min_enemy_roll is not None and self.max_enemy_roll is not None
                and self.min_enemy_roll > self.max_enemy_roll):
            raise ValueError("enemy die roll range is empty")
        if (self.min_chosen_cards < 0 or
                (self.min_chosen_cards and self.min_chosen_cards > self.amount)
                or (self.min_chosen_cards
                    and self.type not in (EffectType.EXHAUST_CHOSEN_CARDS,
                                          EffectType.EXHAUST_CHOSEN_CARD_FOR_COST_ENERGY))):
            raise ValueError("invalid minimum chosen-card count")
        if (self.damage_kind != DamageKind.NORMAL
                and self.type not in (EffectType.DEAL_DAMAGE, EffectType.DEAL_DAMAGE_PER_RESOURCE,
                                      EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE,
                                      EffectType.DEAL_DAMAGE_EQUAL_BLOCK,
                                      EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED,
                                      EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED,
                                      EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE,
                                      EffectType.DEAL_DAMAGE_PER_ORB,
                                      EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND,
                                      EffectType.DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT)):
            raise ValueError("damage kind requires a damage effect")
        if (self.bonus_per_power_played
                and (self.type != EffectType.DEAL_DAMAGE
                     or self.target not in (Target.ENEMY, Target.ALL_ENEMIES,
                                            Target.CHOSEN_ENEMY))):
            raise ValueError("Power-play bonus requires damage to enemies")
        card_effect = self.type in (EffectType.ADD_TO_DISCARD, EffectType.ADD_TO_DRAW_TOP,
                                    EffectType.ADD_TO_DRAW_RANDOM,
                                    EffectType.PLAY_VIRTUAL_ATTACK, EffectType.THROW_ALL_SHIVS)
        if card_effect != (self.card is not None):
            raise ValueError("card is required only for card generation or virtual attack")
        if self.type == EffectType.PLAY_VIRTUAL_ATTACK and (
                self.target not in (Target.ENEMY, Target.ALL_ENEMIES,
                                    Target.CHOSEN_ENEMY)
                or self.amount == 0 or not self.card.is_attack):
            raise ValueError("virtual attack requires an attack card and positive count")
        if self.type == EffectType.PLAY_SCRIED_CARD and (
                self.target != Target.ENEMY or self.amount < 0):
            raise ValueError("Scry autoplay requires an enemy target and nonnegative bonus")
        if self.type == EffectType.THROW_ALL_SHIVS and (
                self.target not in (Target.ENEMY, Target.ALL_ENEMIES,
                                    Target.CHOSEN_ENEMY)
                or not self.card.is_attack):
            raise ValueError("Shiv barrage requires an attack card and enemy target")
        if (self.type == EffectType.ADD_TO_DRAW_TOP
                and self.target not in (Target.SELF, Target.PLAYER,
                                        Target.ALL_PLAYERS)):
            raise ValueError("draw-pile generation must target the player")
        if (self.type == EffectType.ADD_TO_DRAW_RANDOM
                and (self.target not in (Target.SELF, Target.PLAYER)
                     or self.amount < 1)):
            raise ValueError("random draw-pile generation needs a positive player-targeted count")
        if (self.type == EffectType.MOVE_CHOSEN_DISCARD_TO_DRAW_TOP
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("discard-to-draw transfer requires one self-targeted card")
        if (self.type == EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("hand-to-draw transfer requires one self-targeted card")
        if (self.type == EffectType.SEARCH_DRAW_TO_HAND
                and (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("draw-pile search requires a positive self-targeted count")
        if (self.type == EffectType.SEARCH_DRAW_TO_PLAY_TWICE
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("draw-pile double play requires one self-targeted card")
        if (self.type == EffectType.SHUFFLE_DRAW_PILE
                and (self.target != Target.SELF or self.amount != 0)):
            raise ValueError("draw-pile shuffle requires zero amount and self target")
        if (self.type == EffectType.RETURN_CHOSEN_EXHAUST_TO_HAND
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("exhaust recovery requires one self-targeted card")
        if (self.requires_nonempty_hand_before_effects
                and self.type != EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP):
            raise ValueError("initial hand condition requires hand-to-draw transfer")
        if (self.type == EffectType.MOVE_CHOSEN_DISCARD_TO_HAND
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("chosen discard-to-hand transfer requires one self-targeted card")
        if (self.type == EffectType.MOVE_CHOSEN_DISCARD_TO_HAND_RETAIN
                and (self.target != Target.SELF or self.amount <= 0)):
            raise ValueError("retained discard-to-hand transfer requires positive self-targeted count")
        if self.make_moved_card_free and self.type != EffectType.MOVE_CHOSEN_DISCARD_TO_HAND:
            raise ValueError("free moved card requires chosen discard-to-hand transfer")
        if (self.type == EffectType.MOVE_MATCHING_COST_DISCARD_TO_HAND
                and self.target != Target.SELF):
            raise ValueError("discard-to-hand transfer must target self")
        if (self.type == EffectType.MOVE_TOP_DISCARD_IF_COST_TO_HAND
                and self.target != Target.SELF):
            raise ValueError("top-discard transfer must target self")
        required_orb = self.type in (EffectType.CHANNEL_ORB,
                                     EffectType.GAIN_ORB_TYPE_PASSIVE_BONUS,
                                     EffectType.GAIN_ORB_TYPE_EVOKE_BONUS)
        if (required_orb and self.orb is None) or (
                self.orb is not None and not required_orb
                and self.type != EffectType.DEAL_DAMAGE_PER_ORB):
            raise ValueError("orb is required only for channel, orb-type bonus, or orb damage effects")
        power_effect = self.type in (EffectType.APPLY_POWER, EffectType.REMOVE_POWER,
                                     EffectType.APPLY_TIMED_POWER,
                                     EffectType.ATTACH_CARD_TO_ENEMY)
        if power_effect != (self.power is not None):
            raise ValueError("power is required only for power apply/removal effects")
        if power_effect and self.target not in (Target.SELF, Target.ENEMY,
                                                Target.PLAYER) and not (
                (self.type in (EffectType.APPLY_POWER, EffectType.REMOVE_POWER)
                 and self.target == Target.ALL_PLAYERS)
                or (self.type == EffectType.APPLY_POWER
                    and self.target == Target.OTHER_ATTACKING_ENEMIES)):
            raise ValueError("power apply/removal has an unsupported target")
        if self.type == EffectType.APPLY_TIMED_POWER and self.target == Target.PLAYER:
            raise ValueError("timed power must target self")
        if (self.type == EffectType.APPLY_TIMED_POWER
                and (self.target != Target.SELF or self.amount <= 0)):
            raise ValueError("timed power requires positive self-targeted duration")
        if (self.type == EffectType.APPLY_TIMED_POWER
                and (not self.power.triggered_effects or any(
                    triggered.trigger not in (Trigger.TURN_START_AFTER_DRAW,
                                              Trigger.END_TURN_BEFORE_CARDS)
                    for triggered in self.power.triggered_effects))):
            raise ValueError("timed powers require a supported turn phase")
        if (self.type == EffectType.APPLY_TIMED_POWER and len({
                triggered.trigger for triggered in self.power.triggered_effects}) != 1):
            raise ValueError("timed power triggers must share one turn phase")
        if (self.type == EffectType.APPLY_TIMED_POWER and any(
                triggered.defer_to_action_end
                or triggered.max_triggers_per_turn is not None
                or triggered.max_triggers_per_combat is not None
                for triggered in self.power.triggered_effects)):
            raise ValueError("timed powers do not support deferred or limited triggers")
        if (self.type == EffectType.DRAW_AND_QUEUE_PLAY
                and (self.target != Target.SELF or self.amount <= 0)):
            raise ValueError("draw-and-play requires positive self-targeted count")
        if self.exhaust_queued_played and self.type != EffectType.DRAW_AND_QUEUE_PLAY:
            raise ValueError("queued-play exhaustion requires draw-and-play")
        if self.sequential_queued_play and self.type != EffectType.DRAW_AND_QUEUE_PLAY:
            raise ValueError("sequential queued play requires draw-and-play")
        if (self.type == EffectType.REMOVE_POWER
                and (self.amount != 0 or self.power.stack_effects)):
            raise ValueError("power removal requires zero amount and a trigger-only power")
        if self.type == EffectType.GAIN_CURL_UP and self.target != Target.ENEMY:
            raise ValueError("Curl Up requires an enemy target")
        if self.type == EffectType.LOSE_BLOCK and self.target not in (Target.SELF, Target.PLAYER):
            raise ValueError("Block loss must target the player")
        if (self.type == EffectType.EXHAUST_DRAWN_CARD_IF_ENERGY
                and self.target != Target.SELF):
            raise ValueError("drawn-card exhaust must target self")
        if (self.type == EffectType.EXHAUST_CHOSEN_CARDS
                and (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("chosen-card exhaust requires a positive self target count")
        if self.type == EffectType.DRAW_PER_EXHAUST_CARD and self.target != Target.SELF:
            raise ValueError("exhaust-pile draw must target self")
        if self.type == EffectType.DRAW_PER_ORB_TYPE and self.target != Target.SELF:
            raise ValueError("Orb-type draw must target self")
        if self.type == EffectType.DRAW_TO_HAND_SIZE and self.target != Target.SELF:
            raise ValueError("draw-to-hand-size must target self")
        if (self.type == EffectType.REROLL_DIE
                and (self.target != Target.SELF or self.amount != 0)):
            raise ValueError("die reroll requires zero amount and self target")
        if (self.type == EffectType.SELECT_DIE_ROLL
                and (self.target != Target.SELF or self.amount != 6)):
            raise ValueError("die selection requires six faces and self target")
        if (self.type in (EffectType.ADJUST_DIE_UP, EffectType.ADJUST_DIE_DOWN)
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("die adjustment requires one step and self target")
        if (self.type == EffectType.GRANT_DIE_COPY_ANY
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("die copy grant requires one self-targeted copy")
        if (self.type == EffectType.CLEAR_DIE_COPY_ANY
                and (self.target != Target.SELF or self.amount != 0)):
            raise ValueError("die copy removal requires zero amount and self target")
        if (self.type == EffectType.GRANT_DIE_COPY_TWO
                and (self.target != Target.SELF or self.amount != 1)):
            raise ValueError("die-two copy grant requires one self-targeted copy")
        if (self.type == EffectType.CLEAR_DIE_COPY_TWO
                and (self.target != Target.SELF or self.amount != 0)):
            raise ValueError("die-two copy removal requires zero amount and self target")
        if (self.type == EffectType.GRANT_ATTACK_REPLAY
                and (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("attack replay grant requires positive self-targeted amount")
        if self.type == EffectType.CLEAR_ATTACK_REPLAY and self.target != Target.SELF:
            raise ValueError("attack replay removal must target self")
        if (self.type == EffectType.GRANT_ATTACK_TRIPLE
                and (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("triple Attack grant requires positive self-targeted amount")
        if self.type == EffectType.CLEAR_ATTACK_TRIPLE and self.target != Target.SELF:
            raise ValueError("triple Attack removal must target self")
        if (self.type == EffectType.EXHAUST_DRAW_PILE
                and (self.target != Target.SELF or self.amount != 0)):
            raise ValueError("draw pile exhaust requires zero amount and self target")
        if (self.type == EffectType.GRANT_SKILL_REPLAY
                and (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("skill replay grant requires positive self-targeted amount")
        if self.type == EffectType.CLEAR_SKILL_REPLAY and self.target != Target.SELF:
            raise ValueError("skill replay removal must target self")
        if (self.type == EffectType.GAIN_ECHO_FORM
                and (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("Echo Form requires positive self-targeted stacks")
        if self.type == EffectType.REFRESH_ECHO_FORM and self.target != Target.SELF:
            raise ValueError("Echo Form refresh must target self")
        if (self.type == EffectType.DISCARD_HAND_AND_DRAW
                and (self.target != Target.SELF or self.amount != 0)):
            raise ValueError("discard-and-redraw requires zero amount and self target")
        if (self.type == EffectType.DISCARD_NON_RETAIN_HAND
                and (self.target != Target.SELF or self.amount != 0)):
            raise ValueError("non-Retain discard requires zero amount and self target")
        if self.type == EffectType.EXHAUST_HAND and self.target != Target.SELF:
            raise ValueError("hand exhaust must target self")
        if self.type == EffectType.EXHAUST_NON_ATTACK_HAND and self.target != Target.SELF:
            raise ValueError("non-Attack hand exhaust must target self")
        if self.type == EffectType.GAIN_BLOCK_PER_HAND_EXHAUSTED and self.target != Target.SELF:
            raise ValueError("exhaust-scaled Block must target self")
        if (self.type == EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED
                and self.target not in (Target.ENEMY, Target.ALL_ENEMIES)):
            raise ValueError("exhaust-scaled damage must target enemies")
        if (self.type == EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE
                and self.target not in (Target.ENEMY, Target.ALL_ENEMIES)):
            raise ValueError("Exhaust-pile damage must target enemies")
        if (self.type == EffectType.DEAL_DAMAGE_PER_ORB
                and self.target not in (Target.ENEMY, Target.ALL_ENEMIES,
                                        Target.ENEMY_ROW,
                                        Target.CHOSEN_ENEMY_ROW)):
            raise ValueError("Orb-scaled damage must target enemies")
        if (self.type == EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND
                and self.target not in (Target.ENEMY, Target.ALL_ENEMIES)):
            raise ValueError("Skill-scaled damage must target enemies")
        if (self.snapshot_before_effects and self.type not in
                (EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED,
                 EffectType.GAIN_BLOCK_PER_HAND_EXHAUSTED,
                 EffectType.DEAL_DAMAGE_PER_ORB,
                 EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND)):
            raise ValueError("snapshot requires repeated damage or exhaust-scaled Block")
        if self.type == EffectType.GAIN_RITUAL and self.target != Target.ENEMY:
            raise ValueError("Ritual requires an enemy target")
        if (self.type == EffectType.GAIN_BARRICADE
                and (self.target not in (Target.SELF, Target.ENEMY) or self.amount != 0)):
            raise ValueError("Barricade requires zero amount and a player or enemy target")
        if (self.type == EffectType.DEFEAT_SELF
                and (self.target != Target.ENEMY or self.amount != 0)):
            raise ValueError("enemy self-defeat requires zero amount and enemy target")
        if (self.type == EffectType.DRAW_ONE_GAIN_BLOCK_IF_SKILL
                and self.target != Target.SELF):
            raise ValueError("draw and conditional Block requires self target")
        if (self.type == EffectType.DISCARD_CHOSEN_HAND
                and (self.target != Target.SELF or self.amount == 0)):
            raise ValueError("chosen hand discard requires positive self-targeted amount")
        if (self.type == EffectType.EXHAUST_SELF_FROM_DISCARD
                and (self.target != Target.SELF or self.amount != 0)):
            raise ValueError("self exhaust from discard requires zero amount and self target")
        if (self.type == EffectType.GAIN_ENERGY_IF_DISCARDED_THIS_TURN
                and self.target != Target.SELF):
            raise ValueError("discard-conditional Energy requires self target")
        if (self.type == EffectType.GAIN_BLOCK_IF_DISCARDED_THIS_TURN
                and self.target != Target.SELF):
            raise ValueError("discard-conditional Block requires self target")
        if self.type in (EffectType.CHANNEL_ORB, EffectType.GAIN_ORB_TYPE_PASSIVE_BONUS,
                         EffectType.GAIN_ORB_TYPE_EVOKE_BONUS) and self.target != Target.SELF:
            raise ValueError("orb effects must target self")
        if (self.type in (EffectType.EVOKE_ORB, EffectType.RECURSE_ORB)) != (self.target == Target.CHOSEN_ORB):
            raise ValueError("chosen-orb effects must target a chosen orb")
        if self.strength_multiplier < 1:
            raise ValueError("strength multiplier must be positive")
        if (self.strength_multiplier != 1
                and self.type not in (EffectType.DEAL_DAMAGE, EffectType.DEAL_DAMAGE_EQUAL_BLOCK,
                                      EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED,
                                      EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE,
                                      EffectType.DEAL_DAMAGE_PER_ORB,
                                      EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND)):
            raise ValueError("strength multiplier requires attack damage")
        if self.bonus_if_enemy_full_hp < 0:
            raise ValueError("full-HP bonus must be nonnegative")
        if (self.bonus_if_enemy_full_hp
                and (self.type != EffectType.DEAL_DAMAGE
                     or self.target not in (Target.ENEMY, Target.ALL_ENEMIES))):
            raise ValueError("full-HP bonus requires damage to enemies")
        if self.bonus_if_last_discard_cost_zero < 0:
            raise ValueError("zero-cost discard bonus must be nonnegative")
        if (self.bonus_if_last_discard_cost_zero
                and (self.type != EffectType.DEAL_DAMAGE
                     or self.target not in (Target.ENEMY, Target.ALL_ENEMIES))):
            raise ValueError("zero-cost discard bonus requires damage to enemies")
        if self.bonus_per_strike_in_hand < 0:
            raise ValueError("Strike bonus must be nonnegative")
        if (self.bonus_per_strike_in_hand
                and (self.type != EffectType.DEAL_DAMAGE
                     or self.target not in (Target.ENEMY, Target.ALL_ENEMIES))):
            raise ValueError("Strike bonus requires damage to enemies")
        tagged_bonus = self.type in (EffectType.GAIN_CARD_DAMAGE_BONUS,
                                     EffectType.GAIN_CARD_BLOCK_BONUS)
        tagged_deck_effect = self.type in (EffectType.UPGRADE_FIRST_MASTER_DECK_CARD,
                                           EffectType.REMOVE_FIRST_TAGGED_CARD)
        if (tagged_bonus or tagged_deck_effect) != (self.required_card_tag is not None):
            raise ValueError("tagged card effect requires a card tag")
        if tagged_bonus and self.target != Target.SELF:
            raise ValueError("card bonus must target self")
        if self.type == EffectType.RECURSE_ORB and self.amount != 1:
            raise ValueError("recurse must evoke its orb exactly once")
        all_orb_types = (EffectType.REMOVE_ALL_ORBS, EffectType.EVOKE_ALL_ORBS)
        if self.type in all_orb_types:
            if self.target != Target.SELF or self.amount != 0:
                raise ValueError("all-orb effects require zero amount and self target")
            if any(nested.type in all_orb_types for nested in self.per_orb_effects):
                raise ValueError("all-orb effects cannot nest")
        elif self.per_orb_effects:
            raise ValueError("per-orb effects require an all-orb effect")


@dataclass(frozen=True, slots=True)
class TriggeredEffect:
    trigger: Trigger
    probability: float
    effects: tuple[Effect, ...]
    scale_with_power_stacks: bool = False
    requires_living_enemy: bool = False
    requires_combat_continuing: bool = False
    requires_attack: bool = False
    defer_to_action_end: bool = False
    replace_deferred_from_same_source: bool = False
    drawn_card_kinds: tuple[CardKind, ...] = ()
    drawn_card_tags: tuple[CardTag, ...] = ()
    scale_with_trigger_amount: bool = False
    max_triggers_per_turn: int | None = None
    max_triggers_per_combat: int | None = None
    max_player_block_exclusive: int | None = None
    max_player_hp_exclusive: int | None = None
    requires_stance: Stance | None = None
    requires_non_ending_region: bool = False
    requires_other_living_enemy: bool = False
    requires_die_rolls: tuple[int, ...] = ()
    requires_character: BoardGameClass | None = None

    def __post_init__(self) -> None:
        if (self.requires_character is not None
                and not isinstance(self.requires_character, BoardGameClass)):
            raise ValueError("character condition requires a board-game character")
        if self.requires_combat_continuing and not self.defer_to_action_end:
            raise ValueError("combat-continuing condition requires deferred resolution")
        if self.requires_die_rolls and (
                self.trigger != Trigger.DIE_LOCK
                or len(set(self.requires_die_rolls)) != len(self.requires_die_rolls)
                or any(roll not in range(1, 7) for roll in self.requires_die_rolls)):
            raise ValueError("die-roll trigger condition requires unique rolls 1..6")
        if (self.requires_other_living_enemy
                and self.trigger != Trigger.ENEMY_DEFEATED):
            raise ValueError("other living enemy requires enemy-defeat trigger")
        if self.requires_non_ending_region and self.trigger != Trigger.EVENT_ROOM_ENTERED:
            raise ValueError("region condition requires an event-room trigger")
        if not 0 <= self.probability <= 1:
            raise ValueError("trigger probability must be in [0, 1]")
        if (self.drawn_card_kinds or self.drawn_card_tags) and self.trigger != Trigger.CARD_DRAW:
            raise ValueError("drawn-card condition requires the card-draw trigger")
        if self.requires_attack and self.trigger != Trigger.ENEMY_NORMAL_DAMAGE_RECEIVED:
            raise ValueError("attack condition requires enemy normal-damage trigger")
        if self.replace_deferred_from_same_source and not self.defer_to_action_end:
            raise ValueError("deferred replacement requires action-end timing")
        if len(set(self.drawn_card_kinds)) != len(self.drawn_card_kinds):
            raise ValueError("drawn-card kinds must be unique")
        if len(set(self.drawn_card_tags)) != len(self.drawn_card_tags):
            raise ValueError("drawn-card tags must be unique")
        if (self.scale_with_trigger_amount
                and self.trigger not in (Trigger.ENEMY_DEBUFF_TOKENS_APPLIED,
                                         Trigger.ENEMY_HP_LOST,
                                         Trigger.ENEMY_DAMAGE_HP_LOST)):
            raise ValueError("trigger amount scaling requires a quantitative trigger")
        if self.max_triggers_per_turn is not None and self.max_triggers_per_turn <= 0:
            raise ValueError("per-turn trigger limit must be positive")
        if self.max_triggers_per_combat is not None and self.max_triggers_per_combat <= 0:
            raise ValueError("per-combat trigger limit must be positive")
        if self.max_player_block_exclusive is not None and (
                self.trigger != Trigger.PLAYER_BLOCK_GAINED
                or self.max_player_block_exclusive <= 0):
            raise ValueError("player Block limit requires Block-gain trigger")
        if self.max_player_hp_exclusive is not None and self.max_player_hp_exclusive <= 0:
            raise ValueError("player HP limit must be positive")
        object.__setattr__(self, "drawn_card_kinds", tuple(sorted(self.drawn_card_kinds)))
        object.__setattr__(self, "drawn_card_tags", tuple(sorted(self.drawn_card_tags)))


@dataclass(frozen=True, slots=True)
class OrbDefinition:
    key: str
    passive_effects: tuple[Effect, ...]
    evoke_effects: tuple[Effect, ...]
    max_count_with_empty_slots: int | None = None
    loop_eligible: bool = True

    def __post_init__(self) -> None:
        if self.max_count_with_empty_slots is not None and self.max_count_with_empty_slots <= 0:
            raise ValueError("orb cap must be positive")


@dataclass(frozen=True, slots=True)
class PowerDefinition:
    key: str
    stack_effects: tuple[Effect, ...]
    triggered_effects: tuple[TriggeredEffect, ...] = ()
    max_stacks: int | None = None
    prevent_hp_loss: bool = False
    exhaust_source_on_depletion: bool = False
    active_effects: tuple[Effect, ...] = ()
    active_uses_per_turn: int = 0
    auto_activate_at_end_turn: bool = False
    active_scales_with_stacks: bool = False
    expires_after_end_turn: bool = False
    free_skills: bool = False
    exhaust_skills_on_play: bool = False
    blocks_card_play: bool = False
    retained_card_cost_discount_per_stack: int = 0
    defer_stacks_until_end_turn: bool = False
    is_minion: bool = False
    wrath_normal_damage_bonus_per_stack: int = 0
    exhaust_source_on_expiry: bool = False
    remove_power_play_count_on_expiry: bool = False
    skip_final_timed_trigger: bool = False
    timed_trigger_on_expiry_only: bool = False
    incoming_normal_attack_damage_bonus_per_stack: int = 0
    incoming_normal_damage_cap: int | None = None
    defeat_enemy_when_stacks_expire: bool = False
    replace_stacks_on_apply: bool = False
    next_card_energy_cost_per_stack: int = 0
    consume_on_card_play: bool = False
    reset_stacks_after_card_play: int | None = None
    zero_non_hp_loss_damage: bool = False
    orb_damage_all_enemies: OrbDefinition | None = None
    orb_damage_chosen_row: OrbDefinition | None = None
    status_effect: EffectType | None = None
    tracks_player_dexterity: bool = False
    enemy_hp_loss_budget: bool = False
    reapply_stacks: int | None = None
    card_play_budget: bool = False
    prevents_weak: bool = False
    escape_gold_loss_per_stack: int = 0
    negate_incoming_damage: bool = False
    negate_incoming_hp_loss: bool = False
    enemy_turn_ends_to_expire: int | None = None
    decrement_stacks_on_enemy_turn_end: bool = False
    revive_if_group_survives_hp: int = 0
    marks_first_defeat_revival: bool = False
    marks_block_break_mode_shift: bool = False
    marks_different_enemy_rows: bool = False
    expires_on_manual_card_play: bool = False
    enemy_attack_bonus_per_player_power_in_play: int = 0
    min_stacks: int | None = None
    shared_pool_resource: Resource | None = None

    def __post_init__(self) -> None:
        if self.min_stacks is not None:
            if self.min_stacks >= 0:
                raise ValueError("minimum signed power stacks must be negative")
            if self.defer_stacks_until_end_turn:
                raise ValueError("signed power stacks cannot defer stacks")
        if self.revive_if_group_survives_hp < 0:
            raise ValueError("group revival HP must be nonnegative")
        if self.enemy_attack_bonus_per_player_power_in_play < 0:
            raise ValueError("Power-card attack bonus must be nonnegative")
        if self.status_effect is not None and self.status_effect not in (
                EffectType.APPLY_WEAK, EffectType.APPLY_VULNERABLE):
            raise ValueError("unsupported owner-relative status effect")
        if self.exhaust_source_on_depletion and not self.prevent_hp_loss:
            raise ValueError("source-card exhaustion requires HP-loss prevention")
        if self.wrath_normal_damage_bonus_per_stack < 0:
            raise ValueError("Wrath damage bonus must be nonnegative")
        if self.retained_card_cost_discount_per_stack < 0:
            raise ValueError("retained-card discount must be nonnegative")
        if self.incoming_normal_attack_damage_bonus_per_stack < 0:
            raise ValueError("incoming Attack damage bonus must be nonnegative")
        if self.incoming_normal_damage_cap is not None and self.incoming_normal_damage_cap <= 0:
            raise ValueError("incoming normal damage cap must be positive")
        if self.next_card_energy_cost_per_stack < 0:
            raise ValueError("next-card Energy requirement must be nonnegative")
        if self.consume_on_card_play and not self.next_card_energy_cost_per_stack:
            raise ValueError("card-play consumption requires a next-card Energy rule")
        if self.reset_stacks_after_card_play is not None:
            if (not self.next_card_energy_cost_per_stack
                    or self.consume_on_card_play
                    or self.min_stacks is None
                    or self.reset_stacks_after_card_play < self.min_stacks
                    or self.reset_stacks_after_card_play > 0):
                raise ValueError("card-play reset requires a signed next-card Energy rule")
        if self.replace_stacks_on_apply and self.stack_effects:
            raise ValueError("replacing power stacks cannot replay stack effects")
        if self.reapply_stacks is not None and self.reapply_stacks < 0:
            raise ValueError("reapplication stacks must be nonnegative")
        if self.escape_gold_loss_per_stack < 0:
            raise ValueError("escape gold loss must be nonnegative")
        if (self.enemy_turn_ends_to_expire is not None
                and self.enemy_turn_ends_to_expire <= 0):
            raise ValueError("enemy power expiry must take a positive number of turns")
        if (self.decrement_stacks_on_enemy_turn_end
                and self.defeat_enemy_when_stacks_expire):
            raise ValueError("enemy power countdown cannot also cause defeat")
        if ((self.exhaust_source_on_expiry or self.remove_power_play_count_on_expiry)
                and not self.triggered_effects):
            raise ValueError("expiry effects require a triggered power")
        if self.skip_final_timed_trigger and not self.triggered_effects:
            raise ValueError("final-tick suppression requires a triggered power")
        if self.timed_trigger_on_expiry_only and (
                not self.triggered_effects or self.skip_final_timed_trigger):
            raise ValueError("expiry-only trigger requires a timed power trigger")
        if not (self.stack_effects or self.triggered_effects or self.prevent_hp_loss
                or self.active_effects or self.free_skills or self.exhaust_skills_on_play
                or self.blocks_card_play or self.retained_card_cost_discount_per_stack
                or self.incoming_normal_attack_damage_bonus_per_stack
                or self.incoming_normal_damage_cap is not None
                or self.next_card_energy_cost_per_stack
                or self.defeat_enemy_when_stacks_expire
                or self.is_minion or self.wrath_normal_damage_bonus_per_stack
                or self.zero_non_hp_loss_damage or self.orb_damage_all_enemies
                or self.orb_damage_chosen_row
                or self.status_effect is not None or self.tracks_player_dexterity
                or self.enemy_hp_loss_budget or self.card_play_budget
                or self.prevents_weak or self.escape_gold_loss_per_stack
                or self.negate_incoming_damage
                or self.negate_incoming_hp_loss
                or self.enemy_turn_ends_to_expire is not None
                or self.decrement_stacks_on_enemy_turn_end
                or self.revive_if_group_survives_hp
                or self.marks_first_defeat_revival
                or self.marks_block_break_mode_shift
                or self.marks_different_enemy_rows
                or self.expires_on_manual_card_play
                or self.enemy_attack_bonus_per_player_power_in_play):
            raise ValueError("power must define stack behavior or triggers")
        if self.orb_damage_all_enemies and self.orb_damage_chosen_row:
            raise ValueError("orb damage cannot target all enemies and a chosen row")
        for orb in (self.orb_damage_all_enemies, self.orb_damage_chosen_row):
            if orb is not None and not any(
                    effect.type == EffectType.DEAL_DAMAGE
                    and effect.target in (Target.ENEMY, Target.CHOSEN_ENEMY)
                    for effect in orb.passive_effects + orb.evoke_effects):
                raise ValueError("area orb modifier requires single-enemy orb damage")
        if bool(self.active_effects) != bool(self.active_uses_per_turn):
            raise ValueError("active effects require a per-turn use limit")
        if self.active_uses_per_turn < 0:
            raise ValueError("power use limit cannot be negative")
        if self.auto_activate_at_end_turn and not self.active_effects:
            raise ValueError("automatic activation requires active effects")
        if self.max_stacks is not None and self.max_stacks <= 0:
            raise ValueError("maximum power stacks must be positive")
        if self.shared_pool_resource is not None and self.max_stacks is None:
            raise ValueError("shared power pool requires a stack limit")
        if any(effect.type == EffectType.APPLY_POWER for effect in self.stack_effects):
            raise ValueError("power stack effects cannot apply another power")


@dataclass(frozen=True, slots=True)
class CardDefinition:
    key: str
    cost: int
    effects: tuple[Effect, ...]
    exhaust: bool = False
    retain: bool = False
    rebound: bool = False
    upgrade: CardDefinition | None = None
    playable: bool = True
    attack_only_hand: bool = False
    requires_no_other_attacks: bool = False
    ethereal: bool = False
    purge_on_exhaust: bool = False
    end_turn_effects: tuple[Effect, ...] = ()
    on_draw_effects: tuple[Effect, ...] = ()
    on_exhaust_effects: tuple[Effect, ...] = ()
    power: bool = False
    strike: bool = False
    tags: tuple[CardTag, ...] = ()
    min_x_energy: int = 0
    copyable: bool = True
    card_kind: CardKind | None = None
    blocked_by_power: PowerDefinition | None = None
    requires_empty_draw_pile: bool = False
    on_manual_discard_effects: tuple[Effect, ...] = ()
    on_scry_discard_effects: tuple[Effect, ...] = ()
    cost_if_player_lost_hp: int | None = None
    recoverable_from_exhaust: bool = True
    cost_reduction_per_power_played: int = 0
    cost_reduction_per_power_in_play: int = 0
    option_damage_uses_attack_modifiers: bool = False
    on_master_deck_remove_effects: tuple[Effect, ...] = ()
    purgeable: bool = True
    rarity: CardRarity | None = None
    replayable: bool = True
    copyable_by_history: bool = False

    def __post_init__(self) -> None:
        if self.rarity is None:
            rarity_name = RARITY_NAME_BY_KEY.get(self.key.removesuffix("+"))
            if rarity_name is not None:
                object.__setattr__(self, "rarity", CardRarity[rarity_name])
        elif not isinstance(self.rarity, CardRarity):
            raise ValueError("card rarity must be a CardRarity")
        if self.option_damage_uses_attack_modifiers and (
                self.playable or not any(
                    effect.type == EffectType.DEAL_DAMAGE
                    and effect.target in (Target.ENEMY, Target.ALL_ENEMIES)
                    and effect.damage_kind == DamageKind.NORMAL
                    for effect in self.effects)):
            raise ValueError("option attack modifiers require an unplayable normal-damage option")
        if self.cost < -1:
            raise ValueError("card cost must be fixed or X")
        if any(effect.reuse_previous_row_target
               and (index == 0
                    or self.effects[index - 1].target != Target.CHOSEN_ENEMY_ROW)
               for index, effect in enumerate(self.effects)):
            raise ValueError("reused row target requires a preceding row effect")
        if self.requires_no_other_attacks and not self.is_attack:
            raise ValueError("no-other-Attacks condition requires an Attack")
        if self.cost_if_player_lost_hp is not None and self.cost_if_player_lost_hp < 0:
            raise ValueError("conditional cost must be nonnegative")
        if (self.cost_reduction_per_power_played < 0 or
                (self.cost_reduction_per_power_played and self.cost == -1)):
            raise ValueError("Power-play cost reduction requires a nonnegative fixed cost")
        if (self.cost_reduction_per_power_in_play < 0 or
                (self.cost_reduction_per_power_in_play and self.cost == -1)):
            raise ValueError("In-play Power cost reduction requires a nonnegative fixed cost")
        if self.min_x_energy < 0 or (self.cost != -1 and self.min_x_energy):
            raise ValueError("minimum X Energy requires an X-cost card")
        if self.upgrade is not None and self.upgrade.key == self.key:
            raise ValueError("upgraded card needs a distinct key")
        if (any(effect.type == EffectType.PLAY_SCRIED_CARD
                for effect in self.on_scry_discard_effects) and not self.is_attack):
            raise ValueError("Scry autoplay requires an Attack card")

    def upgraded(self) -> CardDefinition:
        if self.upgrade is None:
            raise ValueError(f"card has no upgraded definition: {self.key}")
        return self.upgrade

    @property
    def is_attack(self) -> bool:
        if self.card_kind is not None:
            return self.card_kind == CardKind.ATTACK
        return any(effect.type in (EffectType.DEAL_DAMAGE, EffectType.DEAL_DAMAGE_EQUAL_BLOCK,
                                   EffectType.DEAL_DAMAGE_PER_RESOURCE,
                                   EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE,
                                   EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED,
                                   EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED,
                                   EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE,
                                   EffectType.DEAL_DAMAGE_PER_ORB,
                                   EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND)
                   and effect.target in (Target.ENEMY, Target.ALL_ENEMIES,
                                         Target.OTHER_ENEMY, Target.CHOSEN_ENEMY,
                                         Target.ENEMY_ROW, Target.OTHER_ENEMIES,
                                         Target.SUMMONER,
                                         Target.OTHER_ATTACKING_ENEMIES,
                                         Target.CHOSEN_ENEMY_ROW)
                   for effect in self.effects)

    @property
    def is_skill(self) -> bool:
        if self.card_kind is not None:
            return self.card_kind == CardKind.SKILL
        return self.playable and not self.power and not self.is_attack

    @property
    def kind(self) -> CardKind | None:
        if self.card_kind is not None:
            return self.card_kind
        if self.power:
            return CardKind.POWER
        if self.is_attack:
            return CardKind.ATTACK
        if self.playable:
            return CardKind.SKILL
        return None


@dataclass(frozen=True, slots=True)
class RelicDefinition:
    key: str
    triggered_effects: tuple[TriggeredEffect, ...]
    passive_effects: tuple[Effect, ...] = ()
    active_effects: tuple[Effect, ...] = ()
    active_uses_per_combat: int = 0
    active_uses_per_turn: int = 0
    active_die_rolls: tuple[int, ...] = ()
    die_ability_effects: tuple[Effect, ...] = ()
    die_ability_options: tuple[tuple[Effect, ...], ...] = ()
    die_two_ability_effects: tuple[Effect, ...] = ()
    die_two_compatible: bool = False
    stored_resource: Resource | None = None
    resource_capacity: int | None = None
    resource_action_effects: tuple[Effect, ...] = ()
    active_requires_player_hp_loss: bool = False
    active_requires_power_played_this_turn: bool = False
    retain_unused_energy: bool = False
    x_effect_bonus: int = 0
    usable_as_payment: bool | None = None
    prevent_card_obtain_kinds: tuple[CardKind, ...] = ()
    prevents_campfire_rest: bool = False
    prevents_campfire_smith: bool = False
    consumed_on_equip: bool = False
    redraw_when_offered_for_purchase: bool = False
    initial_charges: int | None = None
    upgrade_obtained_kinds: tuple[CardKind, ...] = ()
    free_upgrade_in_late_elite: bool = False
    payment_requires_charge: bool = False
    consumed_when_charges_deplete: bool = False
    prevents_potion_obtain: bool = False
    run_active_effects: tuple[Effect, ...] = ()
    consumed_on_run_activation: bool = False
    active_window_power: PowerDefinition | None = None
    price: int | None = None

    def __post_init__(self) -> None:
        if self.price is not None and (type(self.price) is not int or self.price <= 0):
            raise ValueError("relic price must be positive")
        if self.active_window_power is not None and not self.active_effects:
            raise ValueError("relic activation window needs active effects")
        if self.consumed_on_run_activation and not self.run_active_effects:
            raise ValueError("consumed run relic needs active effects")
        if (self.initial_charges is not None
                and (type(self.initial_charges) is not int
                     or self.initial_charges <= 0)):
            raise ValueError("relic charges must be positive")
        if len(set(self.upgrade_obtained_kinds)) != len(self.upgrade_obtained_kinds):
            raise ValueError("duplicate card kinds for acquisition upgrade")
        if self.upgrade_obtained_kinds and self.initial_charges is None:
            raise ValueError("acquisition upgrade requires relic charges")
        if self.free_upgrade_in_late_elite and not self.upgrade_obtained_kinds:
            raise ValueError("elite upgrade exemption requires acquisition upgrade")
        if self.payment_requires_charge and self.initial_charges is None:
            raise ValueError("charged payment requires relic charges")
        if self.consumed_when_charges_deplete and self.initial_charges is None:
            raise ValueError("charge depletion requires relic charges")
        if len(set(self.prevent_card_obtain_kinds)) != len(self.prevent_card_obtain_kinds):
            raise ValueError("duplicate prevented card kinds")
        if self.x_effect_bonus < 0:
            raise ValueError("X-effect bonus must be nonnegative")
        if (self.stored_resource is None) != (self.resource_capacity is None):
            raise ValueError("stored relic resource requires a capacity")
        if self.resource_capacity is not None and self.resource_capacity <= 0:
            raise ValueError("stored relic resource capacity must be positive")
        if bool(self.resource_action_effects) != (self.stored_resource is not None):
            raise ValueError("stored relic resource requires an action")
        if bool(self.active_effects) != bool(self.active_uses_per_combat or
                                             self.active_uses_per_turn):
            raise ValueError("active relic effects and use limit must be defined together")
        if self.active_uses_per_turn < 0:
            raise ValueError("per-turn relic use limit cannot be negative")
        if self.active_die_rolls and (not self.active_effects or
                                      not self.active_uses_per_turn or
                                      len(set(self.active_die_rolls)) != len(self.active_die_rolls)
                                      or any(roll not in range(1, 7)
                                             for roll in self.active_die_rolls)):
            raise ValueError("die-gated relic requires unique rolls and per-turn use")
        if self.active_requires_player_hp_loss and not self.active_effects:
            raise ValueError("HP-loss activation requires an active relic effect")
        if self.active_requires_power_played_this_turn and not self.active_effects:
            raise ValueError("Power-play activation requires an active relic effect")
        die_modifiers = (EffectType.REROLL_DIE, EffectType.ADJUST_DIE_UP,
                         EffectType.ADJUST_DIE_DOWN)
        if (any(effect.type in die_modifiers for effect in self.active_effects)
                and (len(self.active_effects) != 1 or
                     self.active_effects[0].type not in die_modifiers)):
            raise ValueError("die modification requires one dedicated active effect")
        if self.active_uses_per_combat < 0:
            raise ValueError("active relic use limit must be nonnegative")
        if self.die_ability_effects and self.die_ability_options:
            raise ValueError("die ability must use effects or options, not both")
        if any(not option for option in self.die_ability_options):
            raise ValueError("die ability options must contain effects")
        if self.die_two_ability_effects and not self.die_two_compatible:
            raise ValueError("die-two effects require die-two compatibility")
        if self.die_two_compatible and not (self.die_ability_effects or
                                            self.die_ability_options):
            raise ValueError("die-two compatibility requires a die ability")
        choices = [effect for effect in self.active_effects
                   if effect.type == EffectType.EXHAUST_CHOSEN_CARDS]
        if len(choices) > 1 or (choices and self.active_effects[0] is not choices[0]):
            raise ValueError("chosen-card exhaust must be the first active effect")


@dataclass(frozen=True, slots=True)
class PotionDefinition:
    key: str
    effects: tuple[Effect, ...]
    triggered_effects: tuple[TriggeredEffect, ...] = ()

    def __post_init__(self) -> None:
        if self.effects and self.triggered_effects:
            raise ValueError("potion must be manually used or automatic")
        if not self.effects and not self.triggered_effects:
            raise ValueError("potion requires an effect or trigger")
        if any(triggered.scale_with_power_stacks for triggered in self.triggered_effects):
            raise ValueError("potion trigger cannot scale with power stacks")
        if (any(effect.type == EffectType.SELECT_DIE_ROLL for effect in self.effects)
                and len(self.effects) != 1):
            raise ValueError("die-selection potion must contain only the die-selection effect")
        choices = [effect for effect in self.effects
                   if effect.type == EffectType.EXHAUST_CHOSEN_CARDS]
        if len(choices) > 1 or (choices and self.effects[0] is not choices[0]):
            raise ValueError("chosen-card exhaust must be the first potion effect")


@dataclass(frozen=True, slots=True)
class EnemyMove:
    key: str
    rolls: tuple[int, ...]
    effects: tuple[Effect, ...]
    intent_effects: tuple[Effect, ...] = ()
    acts_last: bool = False

    def __post_init__(self) -> None:
        if not self.rolls or any(roll not in range(1, 7) for roll in self.rolls):
            raise ValueError("enemy move rolls must be in 1..6")


@dataclass(frozen=True, slots=True)
class ScriptedEnemyMove:
    key: str
    effects: tuple[Effect, ...]
    next_move_index: int | None = None
    next_if_summons_alive: int | None = None
    next_if_no_summons: int | None = None
    acts_last: bool = False


@dataclass(frozen=True, slots=True)
class EnemyDefinition:
    """One enemy, with fixed, die, scripted, or scripted-opening die moves."""

    key: str
    hp: int
    attack: int
    moves: tuple[EnemyMove, ...] = ()
    prebattle_effects: tuple[Effect, ...] = ()
    scripted_moves: tuple[ScriptedEnemyMove, ...] = ()
    scripted_loop_start: int | None = None
    on_first_defeat_effects: tuple[Effect, ...] = ()
    on_first_defeat_next_move_index: int | None = None
    on_first_hp_loss_move: ScriptedEnemyMove | None = None
    revival_group: str | None = None
    on_ally_defeat_keys: tuple[str, ...] = ()
    on_ally_defeat_effects: tuple[Effect, ...] = ()
    on_ally_defeat_move: ScriptedEnemyMove | None = None
    on_lethal_move: ScriptedEnemyMove | None = None
    on_lethal_effects: tuple[Effect, ...] = ()
    lethal_phase_counts_as_kill: bool = False
    on_block_broken_required_power: PowerDefinition | None = None
    on_block_broken_effects: tuple[Effect, ...] = ()
    on_block_broken_next_move_index: int | None = None
    facing_effects_by_move: tuple[tuple[Effect, ...], ...] = ()

    def __post_init__(self) -> None:
        if self.lethal_phase_counts_as_kill and self.on_lethal_move is None:
            raise ValueError("kill-qualified lethal phase requires a lethal move")
        if self.on_lethal_effects and self.on_lethal_move is None:
            raise ValueError("lethal effects require a queued lethal move")
        if self.facing_effects_by_move and (
                len(self.facing_effects_by_move) != len(self.scripted_moves)
                or not any(self.facing_effects_by_move)):
            raise ValueError("facing effects must match scripted moves")
        if self.on_lethal_move is not None:
            move = self.on_lethal_move
            self_defeat = (bool(move.effects)
                           and move.effects[-1].type == EffectType.DEFEAT_SELF
                           and move.effects[-1].target == Target.ENEMY)
            revival = (any(effect.type == EffectType.HEAL
                           and effect.target == Target.ENEMY and effect.amount > 0
                           for effect in move.effects)
                       and move.next_move_index is not None
                       and 0 <= move.next_move_index < len(self.scripted_moves))
            if self.on_first_defeat_effects or not (self_defeat or revival):
                raise ValueError("lethal move must defeat self or heal into a scripted phase")
        if bool(self.on_ally_defeat_keys) != bool(
                self.on_ally_defeat_effects or self.on_ally_defeat_move):
            raise ValueError("ally-defeat reaction needs source keys and behavior")
        if len(set(self.on_ally_defeat_keys)) != len(self.on_ally_defeat_keys):
            raise ValueError("ally-defeat source keys must be unique")
        if self.revival_group is not None and not self.revival_group:
            raise ValueError("revival group must be nonempty")
        if self.hp <= 0 or self.attack < 0:
            raise ValueError("invalid enemy HP or attack")
        if self.moves and sorted(roll for move in self.moves for roll in move.rolls) != list(range(1, 7)):
            raise ValueError("enemy moves must cover each die roll exactly once")
        if self.moves and self.scripted_moves and self.scripted_loop_start is not None:
            raise ValueError("scripted opening cannot loop when followed by die moves")
        if (self.scripted_loop_start is not None
                and not 0 <= self.scripted_loop_start < len(self.scripted_moves)):
            raise ValueError("scripted loop start must name a scripted move")
        for move in self.scripted_moves:
            transitions = (move.next_move_index, move.next_if_summons_alive,
                           move.next_if_no_summons)
            if any(index is not None and not 0 <= index < len(self.scripted_moves)
                   for index in transitions):
                raise ValueError("scripted transition must name a scripted move")
            if (move.next_move_index is not None and
                    (move.next_if_summons_alive is not None or
                     move.next_if_no_summons is not None)):
                raise ValueError("scripted transition cannot mix fixed and conditional moves")
            if ((move.next_if_summons_alive is None) !=
                    (move.next_if_no_summons is None)):
                raise ValueError("scripted summon transition requires both branches")
        if self.on_first_defeat_effects and (
                self.on_first_defeat_effects[0].type != EffectType.HEAL
                or self.on_first_defeat_effects[0].target != Target.ENEMY
                or (self.on_first_defeat_effects[0].amount <= 0
                    and self.on_first_defeat_effects[0].scaling_resource is None)):
            raise ValueError("first-defeat effects must begin with enemy healing")
        if (self.on_first_defeat_next_move_index is not None and
                (not self.on_first_defeat_effects or
                 not 0 <= self.on_first_defeat_next_move_index < len(self.scripted_moves))):
            raise ValueError("first-defeat move must name a scripted move after recovery")
        if (self.on_block_broken_next_move_index is not None and
                not 0 <= self.on_block_broken_next_move_index < len(self.scripted_moves)):
            raise ValueError("Block-break move must name a scripted move")
        if (self.on_block_broken_required_power is not None and
                not (self.on_block_broken_effects or
                     self.on_block_broken_next_move_index is not None)):
            raise ValueError("Block-break condition requires a reaction")
        if self.on_first_hp_loss_move is not None and not self.scripted_moves:
            raise ValueError("first HP-loss move requires scripted enemy moves")


@dataclass(frozen=True, slots=True)
class EncounterRewardDefinition:
    """Run rewards granted by one named board-game encounter."""

    key: str
    gold: int = 0
    potion: bool = False
    relic: bool = False
    upgrade: bool = False

    def __post_init__(self) -> None:
        if not self.key or type(self.gold) is not int or self.gold < 0:
            raise ValueError("encounter reward needs a key and nonnegative gold")

    @property
    def effects(self) -> tuple[Effect, ...]:
        return (
            *((Effect(EffectType.OFFER_GOLD_REWARD, self.gold, Target.SELF),)
              if self.gold else ()),
            *((Effect(EffectType.GAIN_RANDOM_POTIONS, 1, Target.SELF),)
              if self.potion else ()),
            *((Effect(EffectType.GAIN_RANDOM_RELIC_REWARDS, 1, Target.SELF),)
              if self.relic else ()),
            *((Effect(EffectType.OFFER_MASTER_DECK_CARD_UPGRADE, 1,
                      Target.SELF),) if self.upgrade else ()),
        )


@dataclass(frozen=True, slots=True)
class EventOptionDefinition:
    """One selectable outcome in a run event."""

    key: str
    effects: tuple[Effect, ...] = ()
    min_gold: int = 0
    min_transformable_cards: int = 0
    min_upgradable_cards: int = 0
    min_master_deck_cards: int = 0
    required_relic: RelicDefinition | None = None
    revealed_card_slot: int | None = None
    only_if_no_revealed_cards: bool = False
    min_payable_relics: int = 0
    min_potions: int = 0
    stage: str = "intro"
    next_stage: str | None = None
    required_event_die_success: bool | None = None
    required_potion: PotionDefinition | None = None
    required_event_die_faces: tuple[int, ...] = ()
    consumes_event_die_relic_effect: EffectType | None = None
    encounter_pool: tuple[EncounterDefinition, ...] = ()
    encounter_deck: RoomKind | None = None
    combat_reward: EncounterRewardDefinition | None = None
    excluded_character: BoardGameClass | None = None
    opens_shop: bool = False

    def __post_init__(self) -> None:
        if (not self.key or any(not isinstance(effect, Effect)
                                for effect in self.effects)
                or not isinstance(self.stage, str) or not self.stage
                or (self.next_stage is not None
                    and (not isinstance(self.next_stage, str) or not self.next_stage))
                or (self.required_event_die_success is not None
                    and type(self.required_event_die_success) is not bool)
                or (self.required_potion is not None
                    and not isinstance(self.required_potion, PotionDefinition))
                or type(self.required_event_die_faces) is not tuple
                or any(type(face) is not int or not 1 <= face <= 6
                       for face in self.required_event_die_faces)
                or len(set(self.required_event_die_faces)) != len(self.required_event_die_faces)
                or (self.consumes_event_die_relic_effect is not None
                    and (self.consumes_event_die_relic_effect not in
                         (EffectType.REROLL_DIE, EffectType.ADJUST_DIE_UP,
                          EffectType.ADJUST_DIE_DOWN)
                         or self.required_relic is None
                         or not any(effect.type == self.consumes_event_die_relic_effect
                                    for effect in self.effects)
                         or not any(effect.type == self.consumes_event_die_relic_effect
                                    for effect in self.required_relic.active_effects)))
                or type(self.encounter_pool) is not tuple
                or any(not isinstance(encounter, EncounterDefinition)
                       for encounter in self.encounter_pool)
                or (self.encounter_deck is not None
                    and self.encounter_deck not in (RoomKind.COMBAT, RoomKind.ELITE))
                or (self.encounter_pool and self.encounter_deck is not None)
                or (self.encounter_pool and self.combat_reward is None)
                or (self.combat_reward is not None
                    and not self.encounter_pool and self.encounter_deck is None)
                or (self.combat_reward is not None
                    and not isinstance(self.combat_reward, EncounterRewardDefinition))
                or (self.excluded_character is not None
                    and not isinstance(self.excluded_character, BoardGameClass))
                or type(self.opens_shop) is not bool
                or (self.opens_shop and (self.next_stage is not None
                                         or self.encounter_pool
                                         or self.encounter_deck is not None))
                or ((self.encounter_pool or self.encounter_deck is not None)
                    and self.next_stage is not None)
                or type(self.min_gold) is not int or self.min_gold < 0
                or type(self.min_transformable_cards) is not int
                or self.min_transformable_cards < 0
                or type(self.min_upgradable_cards) is not int
                or self.min_upgradable_cards < 0
                or type(self.min_master_deck_cards) is not int
                or self.min_master_deck_cards < 0
                or (self.required_relic is not None
                    and not isinstance(self.required_relic, RelicDefinition))
                or (self.revealed_card_slot is not None
                    and (type(self.revealed_card_slot) is not int
                         or self.revealed_card_slot < 0))
                or type(self.only_if_no_revealed_cards) is not bool
                or type(self.min_payable_relics) is not int
                or self.min_payable_relics < 0
                or type(self.min_potions) is not int
                or self.min_potions < 0
                or (self.only_if_no_revealed_cards and self.revealed_card_slot is not None)
                or (self.revealed_card_slot is None) !=
                (not any(effect.type == EffectType.REMOVE_REVEALED_MASTER_DECK_CARD
                         for effect in self.effects))
                or sum(effect.type == EffectType.REMOVE_REVEALED_MASTER_DECK_CARD
                       for effect in self.effects) > 1
                or (self.revealed_card_slot is not None
                    and self.effects[0].type != EffectType.REMOVE_REVEALED_MASTER_DECK_CARD)):
            raise ValueError("event option needs a key and valid effects")


@dataclass(frozen=True, slots=True)
class EventDefinition:
    """A run event with its visible, ordered choices."""

    key: str
    options: tuple[EventOptionDefinition, ...]
    reveal_master_deck_cards: int = 0
    reveal_payable_relic: bool = False
    select_hidden_payable_relic: bool = False
    locks_relic_activation: bool = False
    first_exordium_floor_skip: bool = False
    first_exordium_skip_marker: RelicDefinition | None = None
    first_exordium_skip_refund_relic: RelicDefinition | None = None
    first_exordium_skip_refund_gold: int = 0
    first_exordium_skip_option: str | None = None

    def __post_init__(self) -> None:
        stages = {option.stage for option in self.options}
        if (not self.key or not self.options
                or any(not isinstance(option, EventOptionDefinition)
                       for option in self.options)
                or type(self.reveal_master_deck_cards) is not int
                or self.reveal_master_deck_cards < 0
                or type(self.reveal_payable_relic) is not bool
                or type(self.select_hidden_payable_relic) is not bool
                or type(self.locks_relic_activation) is not bool
                or type(self.first_exordium_floor_skip) is not bool
                or (self.first_exordium_skip_marker is not None
                    and not isinstance(self.first_exordium_skip_marker, RelicDefinition))
                or (self.first_exordium_skip_refund_relic is not None
                    and not isinstance(self.first_exordium_skip_refund_relic, RelicDefinition))
                or type(self.first_exordium_skip_refund_gold) is not int
                or self.first_exordium_skip_refund_gold < 0
                or (self.first_exordium_skip_option is not None
                    and (not self.first_exordium_floor_skip
                         or not any(option.key == self.first_exordium_skip_option
                                    and option.stage == "intro"
                                    for option in self.options)))
                or ((self.first_exordium_skip_refund_relic is None)
                    != (self.first_exordium_skip_refund_gold == 0))
                or (not self.first_exordium_floor_skip
                    and (self.first_exordium_skip_marker is not None
                         or self.first_exordium_skip_refund_relic is not None))
                or (self.reveal_payable_relic and self.select_hidden_payable_relic)
                or (any(effect.type == EffectType.PAY_REVEALED_RELIC
                        for option in self.options for effect in option.effects)
                    and not self.reveal_payable_relic)
                or (any(effect.type == EffectType.PAY_RANDOM_RELIC
                        for option in self.options for effect in option.effects)
                    and not self.select_hidden_payable_relic)
                or any(option.revealed_card_slot is not None
                       and option.revealed_card_slot >= self.reveal_master_deck_cards
                       for option in self.options)
                or any(any(effect.required_selected_card_rarity is not None
                           for effect in option.effects)
                       and (sum(effect.type == EffectType.REMOVE_MASTER_DECK_CARDS
                                for effect in option.effects) != 1
                            or any(effect.type == EffectType.REMOVE_MASTER_DECK_CARDS
                                   and effect.amount != 1 for effect in option.effects))
                       for option in self.options)
                or any(option.only_if_no_revealed_cards
                       for option in self.options) and self.reveal_master_deck_cards == 0
                or len({option.key for option in self.options}) != len(self.options)):
            raise ValueError("event needs distinct, valid options")
        if ("intro" not in stages
                or any(option.next_stage not in stages
                       for option in self.options if option.next_stage is not None)):
            raise ValueError("event stages need a reachable introductory choice")


@dataclass(frozen=True, slots=True)
class EnemyVariantPoolDefinition:
    """Encounter variants drawn without replacement until the pool refills."""

    key: str
    variants: tuple[EnemyDefinition, ...]

    def __post_init__(self) -> None:
        if (not self.key or not self.variants
                or any(not isinstance(enemy, EnemyDefinition)
                       for enemy in self.variants)):
            raise ValueError("invalid enemy variant pool")


@dataclass(frozen=True, slots=True)
class EncounterDefinition:
    """A named combat group with member positions and its run reward."""

    key: str
    enemies: tuple[EnemyDefinition, ...]
    rows: tuple[int, ...]
    reward: EncounterRewardDefinition | None = None
    variant_pools: tuple[EnemyVariantPoolDefinition | None, ...] = ()

    def __post_init__(self) -> None:
        if (not self.key or not self.enemies
                or any(not isinstance(enemy, EnemyDefinition)
                       for enemy in self.enemies)
                or len(self.rows) != len(self.enemies)
                or any(type(row) is not int or row < 0 for row in self.rows)
                or (self.reward is not None
                    and not isinstance(self.reward, EncounterRewardDefinition))
                or (self.variant_pools and
                    (len(self.variant_pools) != len(self.enemies)
                     or any(pool is not None and
                            (not isinstance(pool, EnemyVariantPoolDefinition)
                             or pool.variants[0] != enemy)
                            for enemy, pool in zip(self.enemies, self.variant_pools))))):
            raise ValueError("invalid encounter definition")


@dataclass(frozen=True, slots=True)
class ScenarioDefinition:
    deck: tuple[str, ...]
    player_hp: int
    enemy_hp: int
    enemy_attack: int
    max_energy: int
    hand_size: int
