"""Mutable runtime values; definitions live outside this module."""

from dataclasses import dataclass, field

from .actions import PlayCard, ReplayCard
from .definitions import BoardGameClass, CardDefinition, CardTag, Effect, EncounterRewardDefinition, EnemyDefinition, OrbDefinition, PotionDefinition, PowerDefinition, RelicDefinition, ScriptedEnemyMove, Stance, Trigger
from .rng import RNG


EffectSnapshot = int | tuple[tuple[int, int], ...]


@dataclass(frozen=True, slots=True)
class PendingCardPlayTriggers:
    play_id: int
    trigger: Trigger | None
    power_stacks: dict[str, int]
    relic_count: int


@dataclass(frozen=True, slots=True)
class PurchaseOffer:
    kind: str
    key: str
    price: int

    def __post_init__(self) -> None:
        if self.kind not in ("potion", "relic") or not self.key or self.price < 0:
            raise ValueError("invalid purchase offer")


@dataclass(frozen=True, slots=True)
class CardEffectContinuation:
    card_key: str
    action: PlayCard | ReplayCard
    remaining_effects: tuple[Effect, ...]
    repetitions_left: int
    was_retained_last_turn: bool
    played_cost: int | None
    exhaust_due_to_power: bool
    skill_replay: bool
    card_play_id: int
    chosen_row_index: int | None = None
    current_enemy_index: int | None = None
    defer_attack_replays: bool = False
    hand_was_nonempty_before_effects: bool | None = None
    remaining_snapshots: tuple[EffectSnapshot | None, ...] = ()
    previous_defeated_targets: frozenset[int] = frozenset()
    scry_autoplay_card: CardDefinition | None = None
    scry_parent: "CardEffectContinuation | None" = None
    scry_discards_after: tuple[str, ...] = ()


@dataclass(frozen=True, slots=True)
class PendingAttackReplay:
    card_key: str
    remaining: int
    x_energy: int | None
    was_retained_last_turn: bool
    played_cost: int | None
    exhaust_due_to_power: bool


@dataclass(frozen=True, slots=True)
class EffectSequenceContinuation:
    remaining_effects: tuple[Effect, ...]
    enemy_index: int
    chosen_hand_indices: tuple[int, ...]
    chosen_discard_index: int | None
    chosen_discard_indices: tuple[int, ...]
    potion_draw_pending: bool


@dataclass(frozen=True, slots=True)
class EndTurnOrbContinuation:
    remaining_orbs: tuple[OrbDefinition, ...]
    cards_before_metallicize: bool


@dataclass(frozen=True, slots=True)
class DrawResultContinuation:
    kind: str
    drawn: tuple[str, ...]
    amount: int
    exhaust_queued_played: bool = False


@dataclass(frozen=True, slots=True)
class PendingEnemyTargetEffect:
    effect: Effect
    attack: bool = False
    card: CardDefinition | None = None
    card_effect: bool = False
    was_retained_last_turn: bool = False
    played_cost: int | None = None
    card_play_id: int | None = None
    x_energy: int | None = None
    snapshot_amount: EffectSnapshot | None = None


@dataclass(slots=True)
class EnemyMember:
    """One enemy's mutable combat values, separate from shared player state."""

    hp: int
    max_hp: int
    attack: int
    definition: EnemyDefinition | None = None
    block: int = 0
    strength: int = 0
    weak: int = 0
    vulnerable: int = 0
    poison: int = 0
    roll: int = 0
    move_index: int | None = None
    power_stacks: dict[str, int] = field(default_factory=dict)
    power_definitions: dict[str, PowerDefinition] = field(default_factory=dict)
    power_turn_ends_remaining: dict[str, int] = field(default_factory=dict)
    curl_up: int = 0
    curl_up_power_key: str | None = None
    ritual: int = 0
    turns_taken: int = 0
    barricade: bool = False
    first_defeat_used: bool = False
    escaped: bool = False
    override_move: ScriptedEnemyMove | None = None
    death_triggered: bool = False
    row: int = 0
    attached_cards: list[tuple[str, str]] = field(default_factory=list)
    half_dead: bool = False
    regrow_power: PowerDefinition | None = None
    ally_defeat_move_active: bool = False
    summoner_index: int | None = None
    pending_lethal_move: bool = False
    summon_slot_group: str | None = None
    summon_slot: int | None = None
    forced_move_index: int | None = None

    def clone(self) -> "EnemyMember":
        return EnemyMember(
            self.hp, self.max_hp, self.attack, self.definition, self.block,
            self.strength, self.weak, self.vulnerable, self.poison, self.roll,
            self.move_index, self.power_stacks.copy(),
            self.power_definitions.copy(), self.power_turn_ends_remaining.copy(),
            self.curl_up, self.curl_up_power_key, self.ritual, self.turns_taken,
            self.barricade, self.first_defeat_used, self.escaped,
            self.override_move, self.death_triggered, self.row,
            self.attached_cards.copy(),
            self.half_dead, self.regrow_power,
            self.ally_defeat_move_active,
            self.summoner_index,
            self.pending_lethal_move,
            self.summon_slot_group,
            self.summon_slot,
            self.forced_move_index,
        )


@dataclass(slots=True)
class GameState:
    player_hp: int
    player_max_hp: int
    enemy_hp: int
    enemy_max_hp: int
    enemy_attack: int
    energy: int
    max_energy: int
    block: int
    turn: int
    hand: list[str]
    draw_pile: list[str]
    discard_pile: list[str]
    cards: dict[str, CardDefinition] = field(repr=False)
    relics: tuple[RelicDefinition, ...] = ()
    enemy_definition: EnemyDefinition | None = None
    rng: RNG = field(default_factory=lambda: RNG(0))
    hand_size: int = 3
    exhaust_pile: list[str] = field(default_factory=list)
    no_draw: bool = False
    enemy_weak: int = 0
    enemy_vulnerable: int = 0
    potions: list[PotionDefinition] = field(default_factory=list)
    player_weak: int = 0
    player_vulnerable: int = 0
    player_strength: int = 0
    player_dexterity: int = 0
    temporary_strength: int = 0
    active_powers: list[str] = field(default_factory=list)
    player_metallicize: int = 0
    player_barricade: bool = False
    player_demon_form: int = 0
    enemy_block: int = 0
    enemy_strength: int = 0
    enemy_roll: int = 0
    enemy_move_index: int | None = None
    enemy_poison: int = 0
    noxious_fumes_single: int = 0
    noxious_fumes_area: int = 0
    card_damage_bonuses: dict[CardTag, int] = field(default_factory=dict)
    cards_played_this_turn: int = 0
    attacks_played_this_turn: int = 0
    extra_draw_per_turn: int = 0
    orbs: list[OrbDefinition] = field(default_factory=list)
    orb_slots: int = 3
    orb_passive_bonus: int = 0
    orb_evoke_bonus: int = 0
    power_stacks: dict[str, int] = field(default_factory=dict)
    orb_type_passive_bonuses: dict[str, int] = field(default_factory=dict)
    powers_played_this_combat: int = 0
    orb_type_evoke_bonuses: dict[str, int] = field(default_factory=dict)
    extra_energy_per_turn: int = 0
    orb_loops: list[int] = field(default_factory=list)
    enemy_curl_up: int = 0
    enemy_power_stacks: dict[str, int] = field(default_factory=dict)
    enemy_curl_up_power_key: str | None = None
    enemy_ritual: int = 0
    enemy_turns_taken: int = 0
    player_power_definitions: dict[str, PowerDefinition] = field(default_factory=dict)
    relic_uses: list[int] = field(default_factory=list)
    last_hand_exhaust_count: int = 0
    player_hp_loss_cap_remaining: int | None = None
    die_roll_locked: bool = True
    initial_die_roll: int = 0
    die_copy_any: int = 0
    die_copy_two: int = 0
    attack_replays: int = 0
    triple_attack_replays: int = 0
    skill_replays: int = 0
    pending_skill_replay: str | None = None
    pending_skill_x_energy: int | None = None
    echo_form_stacks: int = 0
    echo_form_uses: int = 0
    enemy_barricade: bool = False
    enemy_power_definitions: dict[str, PowerDefinition] = field(default_factory=dict)
    pending_discard_count: int = 0
    cards_discarded_this_turn: int = 0
    shivs: int = 0
    shiv_damage_bonus: int = 0
    last_hand_discard_count: int = 0
    deferred_effects: list[tuple[Effect, bool, bool, str | None, int]] = field(default_factory=list)
    retained_hand_indices: set[int] = field(default_factory=set)
    pending_skill_was_retained_last_turn: bool = False
    player_lost_hp_this_combat: bool = False
    free_hand_indices: set[int] = field(default_factory=set)
    pending_draw_discard_choices: int = 0
    chosen_retain_capacity: int = 0
    temporary_chosen_retain_capacity: int = 0
    temporary_retain_all: bool = False
    pending_retain_choice: bool = False
    hp_loss_prevention_sources: list[tuple[PowerDefinition, str | None, int]] = field(default_factory=list)
    power_uses_this_turn: dict[str, int] = field(default_factory=dict)
    pending_hand_to_draw_top: int = 0
    pending_draw_search_count: int = 0
    pending_draw_shuffle: bool = False
    pending_exhaust_choice: bool = False
    block_retention_turns: int = 0
    next_attack_strength: int = 0
    player_gold: int = 0
    zero_cost_attack_damage_bonus: int = 0
    current_play_cost: int | None = None
    trigger_uses_this_turn: dict[tuple[str, str | int, int], int] = field(default_factory=dict)
    pending_skill_exhaust_due_to_power: bool = False
    trigger_uses_this_combat: dict[tuple[str, str | int, int], int] = field(default_factory=dict)
    power_cards_played_this_turn: int = 0
    prevent_gold_gain: bool = False
    stance: Stance = Stance.NEUTRAL
    stance_changed_this_turn: bool = False
    miracles: int = 0
    current_play_miracles: int | None = None
    pending_scry_cards: tuple[str, ...] = ()
    pending_card_effect_continuation: CardEffectContinuation | None = None
    pending_turn_start_after_scry: bool = False
    pending_power_stacks: dict[str, int] = field(default_factory=dict)
    forced_retain_hand_indices: set[int] = field(default_factory=set)
    timed_power_instances: list[tuple[PowerDefinition, int, str | None]] = field(default_factory=list)
    pending_autoplay_cards: tuple[str, ...] = ()
    autoplay_queue: tuple[str, ...] = ()
    pending_autoplay_exhaust: bool = False
    autoplay_exhaust_queue: tuple[bool, ...] = ()
    autoplay_chain_remaining: int = 0
    pending_end_turn_after_autoplay: bool = False
    pending_end_turn_orb_choices: tuple[int, ...] = ()
    relic_uses_this_turn: list[int] = field(default_factory=list)
    card_block_bonuses: dict[CardTag, int] = field(default_factory=dict)
    pending_card_options: tuple[CardDefinition, ...] = ()
    pending_card_options_enemy_index: int = 0
    pending_card_options_autoplay: bool = False
    resolving_autoplay_card: bool = False
    enemy_first_defeat_used: bool = False
    enemy_escaped: bool = False
    pending_draw_double_play: bool = False
    purged_queued_cards: set[str] = field(default_factory=set)
    enemy_power_turn_ends_remaining: dict[str, int] = field(default_factory=dict)
    enemy_override_move: ScriptedEnemyMove | None = None
    potion_capacity: int = 3
    potion_deck: tuple[str, ...] = ()
    pending_potions: list[PotionDefinition] = field(default_factory=list)
    potion_catalog: dict[str, PotionDefinition] = field(default_factory=dict, repr=False)
    relic_deck: tuple[str, ...] = ()
    relic_catalog: dict[str, RelicDefinition] = field(default_factory=dict, repr=False)
    pending_courier_deck_choice: bool = False
    pending_purchase_offer: PurchaseOffer | None = None
    purchased_relics: tuple[RelicDefinition, ...] = ()
    played_cards_this_turn: tuple[CardDefinition, ...] = ()
    enemy_members: list[EnemyMember] = field(default_factory=list)
    active_enemy_index: int = 0
    pending_enemy_target_effects: list[PendingEnemyTargetEffect] = field(default_factory=list)
    pending_attack_vulnerable_targets: set[int] = field(default_factory=set)
    pending_attack_status_cleanup: bool = False
    pending_attack_weak_consumed: bool = False
    pending_turn_start_after_enemy_choice: bool = False
    pending_end_turn_after_enemy_choice: bool = False
    pending_finish_end_turn_after_enemy_choice: bool = False
    pending_end_turn_enemy_phase_after_enemy_choice: bool = False
    pending_die_lock_after_enemy_choice: bool = False
    enemy_death_triggered: bool = False
    enemy_row: int = 0
    enemy_attached_cards: list[tuple[str, str]] = field(default_factory=list)
    current_play_attached: bool = False
    enemy_half_dead: bool = False
    enemy_regrow_power: PowerDefinition | None = None
    enemy_ally_defeat_move_active: bool = False
    enemy_summoner_index: int | None = None
    summon_pools: dict[str, list[EnemyDefinition]] = field(default_factory=dict)
    enemy_pending_lethal_move: bool = False
    enemy_summon_slot_group: str | None = None
    enemy_summon_slot: int | None = None
    summon_slot_choices: dict[tuple[int, str, int], EnemyDefinition] = field(default_factory=dict)
    enemy_forced_move_index: int | None = None

    encounter_reward_key: str | None = None
    encounter_reward: EncounterRewardDefinition | None = None
    monster_variant_pools: dict[str, tuple[int, ...]] = field(default_factory=dict)
    monster_rng_state: int = 0
    pending_end_turn_cards_before_metallicize: bool = False
    pending_card_play_triggers: tuple[PendingCardPlayTriggers, ...] | None = None
    next_card_play_id: int = 0
    current_card_play_id: int | None = None
    pending_end_turn_hand_order: bool = False
    pending_end_turn_hand_effects_after_enemy_choice: bool = False
    pending_end_turn_metallicize_after_cards: bool = False
    autoplay_pool_stack: tuple[tuple[tuple[str, ...], bool, int], ...] = ()
    autoplay_card_selected: bool = False
    pending_draw_count: int = 0
    pending_start_turn_draw: bool = False
    pending_effect_sequence_continuation: EffectSequenceContinuation | None = None
    pending_draw_result_continuation: DrawResultContinuation | None = None
    pending_draw_discard_after_draw: bool = False
    pending_end_turn_orb_continuation: EndTurnOrbContinuation | None = None
    player_hp_lost_this_turn: int = 0
    character: BoardGameClass | None = None
    boss_enemy_index: int | None = None
    pending_attack_replay: PendingAttackReplay | None = None
    pending_scry_discards: tuple[str, ...] = ()
    pending_scry_autoplay: CardDefinition | None = None

    def enemy_snapshot(self) -> EnemyMember:
        return EnemyMember(
            self.enemy_hp, self.enemy_max_hp, self.enemy_attack,
            self.enemy_definition, self.enemy_block, self.enemy_strength,
            self.enemy_weak, self.enemy_vulnerable, self.enemy_poison,
            self.enemy_roll, self.enemy_move_index,
            self.enemy_power_stacks.copy(), self.enemy_power_definitions.copy(),
            self.enemy_power_turn_ends_remaining.copy(), self.enemy_curl_up,
            self.enemy_curl_up_power_key, self.enemy_ritual,
            self.enemy_turns_taken, self.enemy_barricade,
            self.enemy_first_defeat_used, self.enemy_escaped,
            self.enemy_override_move, self.enemy_death_triggered,
            self.enemy_row, self.enemy_attached_cards.copy(),
            self.enemy_half_dead, self.enemy_regrow_power,
            self.enemy_ally_defeat_move_active,
            self.enemy_summoner_index,
            self.enemy_pending_lethal_move,
            self.enemy_summon_slot_group,
            self.enemy_summon_slot,
            self.enemy_forced_move_index,
        )

    def load_enemy(self, member: EnemyMember) -> None:
        self.enemy_hp, self.enemy_max_hp, self.enemy_attack = (
            member.hp, member.max_hp, member.attack)
        self.enemy_definition = member.definition
        self.enemy_block, self.enemy_strength = member.block, member.strength
        self.enemy_weak, self.enemy_vulnerable = member.weak, member.vulnerable
        self.enemy_poison, self.enemy_roll = member.poison, member.roll
        self.enemy_move_index = member.move_index
        self.enemy_power_stacks = member.power_stacks.copy()
        self.enemy_power_definitions = member.power_definitions.copy()
        self.enemy_power_turn_ends_remaining = member.power_turn_ends_remaining.copy()
        self.enemy_curl_up = member.curl_up
        self.enemy_curl_up_power_key = member.curl_up_power_key
        self.enemy_ritual, self.enemy_turns_taken = member.ritual, member.turns_taken
        self.enemy_barricade = member.barricade
        self.enemy_first_defeat_used = member.first_defeat_used
        self.enemy_escaped = member.escaped
        self.enemy_override_move = member.override_move
        self.enemy_death_triggered = member.death_triggered
        self.enemy_row = member.row
        self.enemy_attached_cards = member.attached_cards.copy()
        self.enemy_half_dead = member.half_dead
        self.enemy_regrow_power = member.regrow_power
        self.enemy_ally_defeat_move_active = member.ally_defeat_move_active
        self.enemy_summoner_index = member.summoner_index
        self.enemy_pending_lethal_move = member.pending_lethal_move
        self.enemy_summon_slot_group = member.summon_slot_group
        self.enemy_summon_slot = member.summon_slot
        self.enemy_forced_move_index = member.forced_move_index

    def switch_enemy(self, index: int) -> None:
        if not self.enemy_members:
            if index != 0:
                raise IndexError("enemy index out of range")
            return
        if not 0 <= index < len(self.enemy_members):
            raise IndexError("enemy index out of range")
        if index == self.active_enemy_index:
            return
        self.enemy_members[self.active_enemy_index] = self.enemy_snapshot()
        self.load_enemy(self.enemy_members[index])
        self.active_enemy_index = index

    def living_enemy_indices(self) -> tuple[int, ...]:
        if not self.enemy_members:
            return (0,) if self.enemy_hp > 0 and not self.enemy_escaped else ()
        living = []
        for index, member in enumerate(self.enemy_members):
            if index == self.active_enemy_index:
                alive = self.enemy_hp > 0 and not self.enemy_escaped
            else:
                alive = member.hp > 0 and not member.escaped
            if alive:
                living.append(index)
        return tuple(living)

    def combat_enemy_indices(self) -> tuple[int, ...]:
        """Enemies still keeping combat open, including a queued lethal move."""
        if not self.enemy_members:
            return ((0,) if (self.enemy_hp > 0 or self.enemy_pending_lethal_move)
                    and not self.enemy_escaped else ())
        active = []
        for index, member in enumerate(self.enemy_members):
            if index == self.active_enemy_index:
                present = (self.enemy_hp > 0 or self.enemy_pending_lethal_move)
                escaped = self.enemy_escaped
            else:
                present = member.hp > 0 or member.pending_lethal_move
                escaped = member.escaped
            if present and not escaped:
                active.append(index)
        return tuple(active)

    @property
    def terminal(self) -> bool:
        return self.player_hp <= 0 or not self.combat_enemy_indices()

    @property
    def winner(self) -> str | None:
        if self.player_hp <= 0:
            return "enemy"
        if self.enemy_escaped and not self.enemy_members:
            return "escaped"
        if not self.combat_enemy_indices():
            if self.enemy_escaped or any(member.escaped for member in self.enemy_members):
                return "escaped"
            return "player"
        return None

    def clone(self) -> "GameState":
        return GameState(
            self.player_hp, self.player_max_hp, self.enemy_hp, self.enemy_max_hp,
            self.enemy_attack, self.energy, self.max_energy, self.block, self.turn,
            self.hand.copy(), self.draw_pile.copy(), self.discard_pile.copy(),
            self.cards.copy(), self.relics, self.enemy_definition,
            RNG(self.rng.state), self.hand_size, self.exhaust_pile.copy(),
            self.no_draw, self.enemy_weak, self.enemy_vulnerable,
            self.potions.copy(), self.player_weak, self.player_vulnerable,
            self.player_strength, self.player_dexterity, self.temporary_strength,
            self.active_powers.copy(),
            self.player_metallicize,
            self.player_barricade,
            self.player_demon_form,
            self.enemy_block, self.enemy_strength, self.enemy_roll, self.enemy_move_index,
            self.enemy_poison,
            self.noxious_fumes_single, self.noxious_fumes_area,
            self.card_damage_bonuses.copy(),
            self.cards_played_this_turn, self.attacks_played_this_turn,
            self.extra_draw_per_turn,
            self.orbs.copy(), self.orb_slots,
            self.orb_passive_bonus, self.orb_evoke_bonus,
            self.power_stacks.copy(),
            self.orb_type_passive_bonuses.copy(),
            self.powers_played_this_combat,
            self.orb_type_evoke_bonuses.copy(),
            self.extra_energy_per_turn,
            self.orb_loops.copy(),
            self.enemy_curl_up,
            self.enemy_power_stacks.copy(),
            self.enemy_curl_up_power_key,
            self.enemy_ritual,
            self.enemy_turns_taken,
            self.player_power_definitions.copy(),
            self.relic_uses.copy(),
            self.last_hand_exhaust_count,
            self.player_hp_loss_cap_remaining,
            self.die_roll_locked,
            self.initial_die_roll,
            self.die_copy_any,
            self.die_copy_two,
            self.attack_replays,
            self.triple_attack_replays,
            self.skill_replays,
            self.pending_skill_replay,
            self.pending_skill_x_energy,
            self.echo_form_stacks,
            self.echo_form_uses,
            self.enemy_barricade,
            self.enemy_power_definitions.copy(),
            self.pending_discard_count,
            self.cards_discarded_this_turn,
            self.shivs,
            self.shiv_damage_bonus,
            self.last_hand_discard_count,
            self.deferred_effects.copy(),
            self.retained_hand_indices.copy(),
            self.pending_skill_was_retained_last_turn,
            self.player_lost_hp_this_combat,
            self.free_hand_indices.copy(),
            self.pending_draw_discard_choices,
            self.chosen_retain_capacity,
            self.temporary_chosen_retain_capacity,
            self.temporary_retain_all,
            self.pending_retain_choice,
            self.hp_loss_prevention_sources.copy(),
            self.power_uses_this_turn.copy(),
            self.pending_hand_to_draw_top,
            self.pending_draw_search_count,
            self.pending_draw_shuffle,
            self.pending_exhaust_choice,
            self.block_retention_turns,
            self.next_attack_strength,
            self.player_gold,
            self.zero_cost_attack_damage_bonus,
            self.current_play_cost,
            self.trigger_uses_this_turn.copy(),
            self.pending_skill_exhaust_due_to_power,
            self.trigger_uses_this_combat.copy(),
            self.power_cards_played_this_turn,
            self.prevent_gold_gain,
            self.stance,
            self.stance_changed_this_turn,
            self.miracles,
            self.current_play_miracles,
            self.pending_scry_cards,
            self.pending_card_effect_continuation,
            self.pending_turn_start_after_scry,
            self.pending_power_stacks.copy(),
            self.forced_retain_hand_indices.copy(),
            self.timed_power_instances.copy(),
            self.pending_autoplay_cards,
            self.autoplay_queue,
            self.pending_autoplay_exhaust,
            self.autoplay_exhaust_queue,
            self.autoplay_chain_remaining,
            self.pending_end_turn_after_autoplay,
            self.pending_end_turn_orb_choices,
            self.relic_uses_this_turn.copy(),
            self.card_block_bonuses.copy(),
            self.pending_card_options,
            self.pending_card_options_enemy_index,
            self.pending_card_options_autoplay,
            self.resolving_autoplay_card,
            self.enemy_first_defeat_used,
            self.enemy_escaped,
            self.pending_draw_double_play,
            self.purged_queued_cards.copy(),
            self.enemy_power_turn_ends_remaining.copy(),
            self.enemy_override_move,
            self.potion_capacity,
            self.potion_deck,
            self.pending_potions.copy(),
            self.potion_catalog.copy(),
            self.relic_deck,
            self.relic_catalog.copy(),
            self.pending_courier_deck_choice,
            self.pending_purchase_offer,
            self.purchased_relics,
            self.played_cards_this_turn,
            [member.clone() for member in self.enemy_members],
            self.active_enemy_index,
            self.pending_enemy_target_effects.copy(),
            self.pending_attack_vulnerable_targets.copy(),
            self.pending_attack_status_cleanup,
            self.pending_attack_weak_consumed,
            self.pending_turn_start_after_enemy_choice,
            self.pending_end_turn_after_enemy_choice,
            self.pending_finish_end_turn_after_enemy_choice,
            self.pending_end_turn_enemy_phase_after_enemy_choice,
            self.pending_die_lock_after_enemy_choice,
            self.enemy_death_triggered,
            self.enemy_row,
            self.enemy_attached_cards.copy(),
            self.current_play_attached,
            self.enemy_half_dead,
            self.enemy_regrow_power,
            self.enemy_ally_defeat_move_active,
            self.enemy_summoner_index,
            {key: pool.copy() for key, pool in self.summon_pools.items()},
            self.enemy_pending_lethal_move,
            self.enemy_summon_slot_group,
            self.enemy_summon_slot,
            self.summon_slot_choices.copy(),
            self.enemy_forced_move_index,
            self.encounter_reward_key,
            self.encounter_reward,
            self.monster_variant_pools.copy(),
            self.monster_rng_state,
            self.pending_end_turn_cards_before_metallicize,
            (None if self.pending_card_play_triggers is None else
             tuple(PendingCardPlayTriggers(item.play_id, item.trigger,
                                           item.power_stacks.copy(), item.relic_count)
                   for item in self.pending_card_play_triggers)),
            self.next_card_play_id,
            self.current_card_play_id,
            self.pending_end_turn_hand_order,
            self.pending_end_turn_hand_effects_after_enemy_choice,
            self.pending_end_turn_metallicize_after_cards,
            self.autoplay_pool_stack,
            self.autoplay_card_selected,
            self.pending_draw_count,
            self.pending_start_turn_draw,
            self.pending_effect_sequence_continuation,
            self.pending_draw_result_continuation,
            self.pending_draw_discard_after_draw,
            self.pending_end_turn_orb_continuation,
            self.player_hp_lost_this_turn,
            self.character,
            self.boss_enemy_index,
            self.pending_attack_replay,
            self.pending_scry_discards,
            self.pending_scry_autoplay,
        )
