"""Pure step API: actions return a new state and never alter their input."""

from contextlib import contextmanager, nullcontext
from dataclasses import replace
from itertools import combinations, permutations, product

from .actions import (Action, BuyPurchaseOffer, ClaimPendingPotion, ChooseAutoplayOrder, ChooseCardOption, ChooseCourierDeck, ChooseDrawPileCards, ChooseDrawPileCardToPlayTwice, ChooseEndTurnHandOrder, ChooseEnemyTarget, ChooseExhaustCard, ChooseRetainCards, ChooseScryDiscards, ContinueAutoplay, CopyDieAbility, DeclineDieCopy, DiscardCard, DiscardCards, DiscardExcessShiv, DiscardPendingPotion, DiscardPotion, DiscardPurchaseOffer,
                      DeclineTwoDieCopy, EndTurn,
                      LockDieRoll, PlayCard, PlayQueuedCard, PutHandCardOnDrawTop, ReplayCard, ResolvePendingEndTurn, SelectDieRoll,
                      UsePotion, UseRelic, UsePower, UseShiv, UseMiracle)
from .content.cards import CARDS
from .content.scenarios import STARTER_COMBAT
from .definitions import ENERGY_CAP, STANCE_RULES, BoardGameClass, CardDefinition, CardTag, DamageKind, Effect, EffectType, EnemyDefinition, EnemyMove, OrbDefinition, PotionDefinition, RelicDefinition, Resource, ScriptedEnemyMove, Stance, Target, Trigger, TriggeredEffect
from .rng import RNG
from .state import (CardEffectContinuation, DrawResultContinuation,
                    EffectSequenceContinuation, EffectSnapshot, EndTurnOrbContinuation,
                    EnemyMember, GameState, PendingCardPlayTriggers, PendingEnemyTargetEffect,
                    PendingAttackReplay, PurchaseOffer)


class IllegalAction(ValueError):
    pass


@contextmanager
def _target_enemy(state: GameState, index: int):
    previous = state.active_enemy_index
    state.switch_enemy(index)
    try:
        yield
    finally:
        state.switch_enemy(previous)


_DIE_MODIFIERS = (EffectType.REROLL_DIE, EffectType.ADJUST_DIE_UP,
                  EffectType.ADJUST_DIE_DOWN)


def _pop_hand(state: GameState, index: int) -> str:
    key = state.hand.pop(index)
    state.retained_hand_indices = {
        held if held < index else held - 1
        for held in state.retained_hand_indices if held != index
    }
    state.free_hand_indices = {
        held if held < index else held - 1
        for held in state.free_hand_indices if held != index
    }
    state.forced_retain_hand_indices = {
        held if held < index else held - 1
        for held in state.forced_retain_hand_indices if held != index
    }
    return key


def _clear_hand(state: GameState) -> None:
    state.hand.clear()
    state.retained_hand_indices.clear()
    state.free_hand_indices.clear()
    state.forced_retain_hand_indices.clear()


def _advance_draw_discard_choices(state: GameState) -> None:
    while not state.pending_discard_count and state.pending_draw_discard_choices:
        state.pending_draw_discard_choices -= 1
        _draw(state, 1)
        if state.pending_draw_count or state.pending_enemy_target_effects:
            state.pending_draw_discard_after_draw = True
            return
        if state.hand:
            state.pending_discard_count = 1


def _effective_card_cost(state: GameState, card: CardDefinition, *,
                         retained_last_turn: bool = False) -> int:
    cost = (card.cost_if_player_lost_hp
            if state.player_lost_hp_this_combat and card.cost_if_player_lost_hp is not None
            else card.cost)
    if cost < 0:
        return cost
    discount = state.powers_played_this_combat * card.cost_reduction_per_power_played
    discount += len(state.active_powers) * card.cost_reduction_per_power_in_play
    if retained_last_turn:
        discount += sum(
            state.power_stacks.get(key, 0) * power.retained_card_cost_discount_per_stack
            for key, power in state.player_power_definitions.items())
    return max(0, cost - discount)


def _next_card_energy_requirement(state: GameState) -> int | None:
    requirements = (
        state.power_stacks.get(key, 0) * power.next_card_energy_cost_per_stack
        for key, power in state.player_power_definitions.items()
        if power.next_card_energy_cost_per_stack and state.power_stacks.get(key, 0) > 0
    )
    return max(requirements, default=None)


def _consume_card_play_powers(state: GameState) -> None:
    for key, power in tuple(state.player_power_definitions.items()):
        if (power.reset_stacks_after_card_play is not None
                and state.power_stacks.get(key, 0) > 0):
            state.power_stacks[key] = power.reset_stacks_after_card_play
        elif power.consume_on_card_play and state.power_stacks.get(key, 0):
            state.power_stacks.pop(key, None)
            state.player_power_definitions.pop(key, None)


def _expire_manual_play_powers(state: GameState) -> None:
    for key, power in tuple(state.player_power_definitions.items()):
        if power.expires_on_manual_card_play and state.power_stacks.get(key, 0):
            state.power_stacks.pop(key, None)
            state.player_power_definitions.pop(key, None)


def _resource_amount(state: GameState, resource: Resource, *, pre_payment: bool = False) -> int:
    return {
        Resource.MIRACLES: (state.current_play_miracles
                            if pre_payment and state.current_play_miracles is not None
                            else state.miracles),
        Resource.SHIVS: state.shivs,
        Resource.ENERGY: state.energy,
        Resource.ENEMY_POISON: state.enemy_poison,
        Resource.PLAYER_BLOCK: state.block,
        Resource.HAND_CARDS: len(state.hand),
        Resource.POWERS_PLAYED_THIS_COMBAT: state.powers_played_this_combat,
        Resource.PLAYER_POWERS_IN_PLAY: len(state.active_powers),
        Resource.PLAYERS_IN_COMBAT: 1,
        Resource.ATTACKS_PLAYED_THIS_TURN: state.attacks_played_this_turn,
    }[resource]


def _spend_card_energy(state: GameState, amount: int) -> None:
    energy_spent = min(state.energy, amount)
    state.energy -= energy_spent
    state.miracles -= amount - energy_spent


def _active_power_has(state: GameState, attribute: str) -> bool:
    return any(state.power_stacks.get(key, 0) > 0 and getattr(power, attribute)
               for key, power in state.player_power_definitions.items())


def _enemy_prevents_weak(state: GameState) -> bool:
    return any(power.prevents_weak and key in state.enemy_power_stacks
               for key, power in state.enemy_power_definitions.items())


def _has_poison_proccer(state: GameState) -> bool:
    return any(
        state.power_stacks.get(key, 0) > 0
        and any(triggered.trigger == Trigger.END_TURN_BEFORE_CARDS
                and any(effect.type == EffectType.PROC_POISON
                        for effect in triggered.effects)
                for triggered in power.triggered_effects)
        for key, power in state.player_power_definitions.items()
    )


def _ensure_poison_proccer(state: GameState) -> None:
    if state.enemy_poison <= 0 or state.enemy_hp <= 0 or _has_poison_proccer(state):
        return
    from .content.board_game.powers.poison_proccer import POWER as POISON_PROCCER

    state.player_power_definitions[POISON_PROCCER.key] = POISON_PROCCER
    state.power_stacks[POISON_PROCCER.key] = 1


def _sync_enemy_poison_power(state: GameState) -> None:
    from .content.board_game.powers.poison import POWER as POISON

    if state.enemy_poison <= 0:
        state.enemy_power_stacks.pop(POISON.key, None)
        state.enemy_power_definitions.pop(POISON.key, None)
    else:
        state.enemy_power_definitions[POISON.key] = POISON
        state.enemy_power_stacks[POISON.key] = state.enemy_poison


def _poison_pool_limit_for_active_enemy(state: GameState) -> int:
    from .content.board_game.powers.poison import POWER as POISON

    assert POISON.shared_pool_resource == Resource.TOTAL_ENEMY_POISON
    assert POISON.max_stacks is not None
    other_poison = sum(state.enemy_members[index].poison
                       for index in state.living_enemy_indices()
                       if index != state.active_enemy_index)
    return max(0, POISON.max_stacks - other_poison)


def _sync_status_power(state: GameState, *, player: bool,
                       status_effect: EffectType, amount: int) -> None:
    definitions = (state.player_power_definitions if player
                   else state.enemy_power_definitions)
    stacks = state.power_stacks if player else state.enemy_power_stacks
    found = False
    for key, power in tuple(definitions.items()):
        if power.status_effect != status_effect:
            continue
        found = True
        if amount:
            stacks[key] = amount
        else:
            stacks.pop(key, None)
            definitions.pop(key, None)
    if amount and not found:
        if status_effect == EffectType.APPLY_WEAK:
            from .content.board_game.powers.weak import POWER as STATUS
        elif status_effect == EffectType.APPLY_VULNERABLE:
            from .content.board_game.powers.vulnerable import POWER as STATUS
        else:
            return
        definitions[STATUS.key] = STATUS
        stacks[STATUS.key] = amount


def _sync_dexterity_power(state: GameState) -> None:
    found = False
    for key, power in tuple(state.player_power_definitions.items()):
        if not power.tracks_player_dexterity:
            continue
        found = True
        if state.player_dexterity:
            state.power_stacks[key] = state.player_dexterity
        else:
            state.power_stacks.pop(key, None)
            state.player_power_definitions.pop(key, None)
    if state.player_dexterity and not found:
        from .content.board_game.powers.dexterity import POWER as DEXTERITY

        state.player_power_definitions[DEXTERITY.key] = DEXTERITY
        state.power_stacks[DEXTERITY.key] = state.player_dexterity


def _free_power_keys(state: GameState, card: CardDefinition) -> tuple[str, ...]:
    return tuple(key for key, power in state.player_power_definitions.items()
                 if state.power_stacks.get(key, 0) > 0
                 and any(effect.type == EffectType.GRANT_NEXT_CARD_FREE
                         or (card.is_attack and
                             effect.type == EffectType.GRANT_NEXT_ATTACK_FREE)
                         for effect in power.stack_effects))


def _consume_free_powers(state: GameState, keys: tuple[str, ...]) -> None:
    for key in keys:
        remaining = state.power_stacks[key] - 1
        if remaining:
            state.power_stacks[key] = remaining
        else:
            state.power_stacks.pop(key)
            state.player_power_definitions.pop(key, None)


def _orb_hit_count(state: GameState, effect: Effect) -> int:
    return (sum(effect.orb is None or orb.key == effect.orb.key for orb in state.orbs)
            + effect.extra_orb_hits)


def _consume_hp_loss_prevention(state: GameState) -> bool:
    if not state.hp_loss_prevention_sources:
        return False
    power, source_key, remaining = state.hp_loss_prevention_sources[0]
    if remaining == 1:
        state.hp_loss_prevention_sources.pop(0)
        if power.exhaust_source_on_depletion and source_key is not None:
            if source_key in state.active_powers:
                state.active_powers.remove(source_key)
            _exhaust_card(state, source_key)
    else:
        state.hp_loss_prevention_sources[0] = (power, source_key, remaining - 1)
    total = state.power_stacks.get(power.key, 0) - 1
    if total > 0:
        state.power_stacks[power.key] = total
    else:
        state.power_stacks.pop(power.key, None)
        state.player_power_definitions.pop(power.key, None)
    return True


def _lose_player_hp(state: GameState, amount: int, *, from_damage: bool = False) -> int:
    lost = max(0, amount)
    if state.player_hp_loss_cap_remaining is not None:
        lost = min(lost, state.player_hp_loss_cap_remaining)
    lost = min(lost, state.player_hp)
    if lost and _consume_hp_loss_prevention(state):
        return 0
    if state.player_hp_loss_cap_remaining is not None:
        state.player_hp_loss_cap_remaining -= lost
    state.player_hp = max(0, state.player_hp - lost)
    if lost:
        state.player_lost_hp_this_combat = True
        state.player_hp_lost_this_turn += lost
    if lost and state.player_hp == 0:
        _trigger_automatic_potion(state, Trigger.PLAYER_FATAL_HP_LOSS)
        if from_damage and state.player_hp == 0:
            _trigger_automatic_potion(state, Trigger.PLAYER_FATAL_DAMAGE)
    return lost


def _trigger_automatic_potion(state: GameState, trigger: Trigger) -> None:
    for index, potion in enumerate(state.potions):
        for triggered in potion.triggered_effects:
            if (triggered.trigger == trigger
                    and (not triggered.requires_die_rolls
                         or state.enemy_roll in triggered.requires_die_rolls)
                    and (not triggered.requires_other_living_enemy
                         or bool(state.living_enemy_indices()))
                    and (triggered.requires_stance is None or
                         state.stance == triggered.requires_stance)
                    and (triggered.requires_character is None or
                         state.character == triggered.requires_character)
                    and (not triggered.requires_living_enemy or state.enemy_hp > 0)
                    and (triggered.probability == 1.0 or
                         (triggered.probability > 0.0 and
                          state.rng.random() < triggered.probability))):
                state.potions.pop(index)
                for effect in triggered.effects:
                    if triggered.defer_to_action_end:
                        state.deferred_effects.append((effect, triggered.requires_living_enemy,
                                                       triggered.requires_combat_continuing,
                                                       None, state.active_enemy_index))
                    else:
                        _resolve(state, effect)
                return


def _outgoing_damage(state: GameState, effect: Effect, *, attack: bool,
                     card: CardDefinition | None,
                     was_retained_last_turn: bool = False) -> int:
    if _active_power_has(state, "zero_non_hp_loss_damage"):
        return 0
    damage = (state.block if effect.type == EffectType.DEAL_DAMAGE_EQUAL_BLOCK else
              len(state.hand) + effect.amount
              if effect.type == EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE else
              len(state.exhaust_pile) + effect.amount
              if effect.type == EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE else effect.amount)
    if was_retained_last_turn:
        damage += effect.bonus_if_retained_last_turn
    damage += effect.bonus_per_retain_in_hand * sum(
        state.cards[key].retain for key in state.hand
    )
    if effect.scaling_resource is not None:
        damage += effect.bonus_per_resource_unit * _resource_amount(
            state, effect.scaling_resource, pre_payment=True)
    if state.enemy_hp == state.enemy_max_hp:
        damage += effect.bonus_if_enemy_full_hp
    if state.discard_pile and state.cards[state.discard_pile[-1]].cost == 0:
        damage += effect.bonus_if_last_discard_cost_zero
    damage += effect.bonus_per_strike_in_hand * sum(state.cards[key].strike for key in state.hand)
    damage += effect.bonus_per_power_played * state.powers_played_this_combat
    if effect.min_player_gold is not None and state.player_gold >= effect.min_player_gold:
        damage += effect.bonus_if_player_gold
    if state.enemy_poison > 0:
        damage += effect.bonus_if_enemy_poisoned
    damage += effect.bonus_per_enemy_weak * state.enemy_weak
    damage += effect.bonus_per_enemy_poison * state.enemy_poison
    if state.turn == 1:
        damage += effect.bonus_on_first_turn
    if state.shivs:
        damage += effect.bonus_if_shivs
    if effect.damage_kind == DamageKind.NORMAL:
        damage += STANCE_RULES[state.stance].normal_attack_damage_bonus
        if attack:
            damage += sum(
                state.enemy_power_stacks.get(key, 0)
                * power.incoming_normal_attack_damage_bonus_per_stack
                for key, power in state.enemy_power_definitions.items()
            )
        if state.stance == Stance.WRATH:
            damage += sum(
                state.power_stacks.get(key, 0) * power.wrath_normal_damage_bonus_per_stack
                for key, power in state.player_power_definitions.items()
            )
    if attack:
        damage += state.player_strength * effect.strength_multiplier
        if card is not None:
            damage += sum(state.card_damage_bonuses.get(tag, 0) for tag in card.tags)
            if state.current_play_cost == 0 and card.cost != -1:
                damage += state.zero_cost_attack_damage_bonus
    if effect.damage_kind == DamageKind.NORMAL:
        if attack and state.player_weak and state.enemy_vulnerable:
            pass
        elif attack and state.player_weak:
            damage = max(0, damage - 1)
        elif state.enemy_vulnerable:
            damage *= 2
    return damage


def _resolve_orb_effects(state: GameState, orb: OrbDefinition, *, evoke: bool) -> None:
    bonus = state.orb_evoke_bonus if evoke else state.orb_passive_bonus
    if evoke:
        bonus += state.orb_type_evoke_bonuses.get(orb.key, 0)
    else:
        bonus += state.orb_type_passive_bonuses.get(orb.key, 0)
    effects = orb.evoke_effects if evoke else orb.passive_effects
    area_damage = any(
        state.power_stacks.get(key, 0) > 0
        and power.orb_damage_all_enemies is not None
        and power.orb_damage_all_enemies.key == orb.key
        for key, power in state.player_power_definitions.items()
    )
    row_damage = any(
        state.power_stacks.get(key, 0) > 0
        and power.orb_damage_chosen_row is not None
        and power.orb_damage_chosen_row.key == orb.key
        for key, power in state.player_power_definitions.items()
    )
    for effect in effects:
        target = (Target.CHOSEN_ENEMY_ROW
                  if row_damage and effect.type == EffectType.DEAL_DAMAGE
                  and effect.target in (Target.ENEMY, Target.CHOSEN_ENEMY)
                  else Target.ALL_ENEMIES
                  if area_damage and effect.type == EffectType.DEAL_DAMAGE
                  and effect.target in (Target.ENEMY, Target.CHOSEN_ENEMY)
                  else Target.ENEMY
                  if effect.target == Target.CHOSEN_ENEMY
                  and len(state.living_enemy_indices()) == 1
                  else effect.target)
        _resolve(state, replace(effect, amount=max(0, effect.amount + bonus),
                                target=target,
                                damage_kind=(DamageKind.THORNS
                                             if effect.type == EffectType.DEAL_DAMAGE
                                             else effect.damage_kind)))


def _gain_player_block(state: GameState, amount: int) -> None:
    if amount <= 0:
        return
    state.block += amount
    _trigger(state, Trigger.PLAYER_BLOCK_GAINED, trigger_amount=amount)


def _effective_x_energy(state: GameState, chosen_energy: int) -> int:
    return chosen_energy + sum(relic.x_effect_bonus for relic in state.relics)


def _enemy_is_minion(state: GameState) -> bool:
    return any(state.enemy_power_stacks.get(key, 0) > 0 and power.is_minion
               for key, power in state.enemy_power_definitions.items())


def _qualifying_defeat_target(state: GameState, indices: set[int],
                              effect: Effect) -> int | None:
    for index in sorted(indices):
        with _target_enemy(state, index):
            if not effect.excludes_minion or not _enemy_is_minion(state):
                return index
    return None


def _enemy_attack_power_bonus(state: GameState) -> int:
    return len(state.active_powers) * sum(
        state.enemy_power_stacks.get(key, 0)
        * power.enemy_attack_bonus_per_player_power_in_play
        for key, power in state.enemy_power_definitions.items())


def _enemy_attack_hit_value(state: GameState, effect: Effect) -> int:
    return effect.amount + state.enemy_strength + _enemy_attack_power_bonus(state)


def _is_enemy_player_attack(effect: Effect) -> bool:
    return (effect.type == EffectType.DEAL_DAMAGE
            and effect.target in (Target.PLAYER, Target.ALL_PLAYERS))


def _gain_energy(state: GameState, amount: int) -> None:
    state.energy = min(ENERGY_CAP, state.energy + amount)


def _recover_enemy_from_first_defeat(state: GameState) -> None:
    enemy = state.enemy_definition
    if state.enemy_hp > 0:
        return
    if state.enemy_pending_lethal_move:
        return
    if (not state.enemy_first_defeat_used and enemy is not None
            and enemy.on_lethal_move is not None):
        state.enemy_first_defeat_used = True
        state.enemy_pending_lethal_move = True
        state.enemy_override_move = enemy.on_lethal_move
        state.enemy_attack = sum(
            _enemy_attack_hit_value(state, effect)
            for effect in enemy.on_lethal_move.effects
            if _is_enemy_player_attack(effect))
        for effect in enemy.on_lethal_effects:
            _resolve(state, effect)
        return
    if (not state.enemy_first_defeat_used and enemy is not None
            and enemy.on_first_defeat_effects):
        state.enemy_first_defeat_used = True
        for effect in enemy.on_first_defeat_effects:
            _resolve(state, effect)
        if state.enemy_hp > 0 and enemy.on_first_defeat_next_move_index is not None:
            index = enemy.on_first_defeat_next_move_index
            state.enemy_forced_move_index = index
            state.enemy_move_index = index
            state.enemy_override_move = None
            state.enemy_attack = sum(
                _enemy_attack_hit_value(state, effect)
                for effect in enemy.scripted_moves[index].effects
                if _is_enemy_player_attack(effect))
    if state.enemy_hp == 0 and not state.enemy_death_triggered:
        state.enemy_death_triggered = True
        _trigger(state, Trigger.ENEMY_DEFEATED)
        for _, card_key in state.enemy_attached_cards:
            state.discard_pile.append(card_key)
        state.enemy_attached_cards.clear()
        _react_to_ally_defeat(state)
        regrow_power = next((power for key, power in state.enemy_power_definitions.items()
                             if state.enemy_power_stacks.get(key, 0)
                             and power.revive_if_group_survives_hp), None)
        if regrow_power is not None and _has_living_revival_ally(state):
            state.enemy_half_dead = True
            state.enemy_regrow_power = regrow_power
            state.enemy_power_stacks.clear()
            state.enemy_power_definitions.clear()
            state.enemy_power_turn_ends_remaining.clear()
            state.enemy_block = 0
            state.enemy_strength = 0
            state.enemy_weak = 0
            state.enemy_vulnerable = 0
            state.enemy_poison = 0
            state.enemy_curl_up = 0
            state.enemy_curl_up_power_key = None
            state.enemy_ritual = 0


def _has_living_revival_ally(state: GameState) -> bool:
    group = (state.enemy_definition.revival_group
             if state.enemy_definition is not None else None)
    if group is None:
        return False
    return any((state.enemy_definition if index == state.active_enemy_index
                else state.enemy_members[index].definition).revival_group == group
               for index in state.living_enemy_indices())


def _react_to_ally_defeat(state: GameState) -> None:
    defeated_key = (state.enemy_definition.key
                    if state.enemy_definition is not None else None)
    if defeated_key is None:
        return
    for index in state.living_enemy_indices():
        with _target_enemy(state, index):
            enemy = state.enemy_definition
            if enemy is None or defeated_key not in enemy.on_ally_defeat_keys:
                continue
            for effect in enemy.on_ally_defeat_effects:
                _resolve(state, effect)
            if enemy.on_ally_defeat_move is not None:
                state.enemy_ally_defeat_move_active = True
                state.enemy_override_move = enemy.on_ally_defeat_move
                state.enemy_attack = sum(
                    _enemy_attack_hit_value(state, effect)
                    for effect in enemy.on_ally_defeat_move.effects
                    if _is_enemy_player_attack(effect))


def _revive_half_dead_enemies(state: GameState) -> None:
    for index in range(len(state.enemy_members)):
        with _target_enemy(state, index):
            if not state.enemy_half_dead or not _has_living_revival_ally(state):
                continue
            power = state.enemy_regrow_power
            assert power is not None
            state.enemy_hp = min(state.enemy_max_hp, power.revive_if_group_survives_hp)
            state.enemy_half_dead = False
            state.enemy_regrow_power = None
            state.enemy_death_triggered = False
            state.enemy_turns_taken = 0
            state.enemy_power_definitions[power.key] = power
            state.enemy_power_stacks[power.key] = 1


def _react_to_first_enemy_hp_loss(state: GameState) -> None:
    enemy = state.enemy_definition
    if (enemy is None or enemy.on_first_hp_loss_move is None
            or state.enemy_turns_taken != 0 or state.enemy_hp <= 0
            or state.enemy_override_move is not None):
        return
    state.enemy_override_move = enemy.on_first_hp_loss_move
    state.enemy_attack = sum(
        _enemy_attack_hit_value(state, effect)
        for effect in enemy.on_first_hp_loss_move.effects
        if _is_enemy_player_attack(effect)
    )


def _react_to_enemy_block_broken(state: GameState) -> None:
    enemy = state.enemy_definition
    if enemy is None or state.enemy_hp <= 0:
        return
    required = enemy.on_block_broken_required_power
    if (required is not None and
            state.enemy_power_stacks.get(required.key, 0) <= 0):
        return
    for effect in enemy.on_block_broken_effects:
        _resolve(state, effect)
    if enemy.on_block_broken_next_move_index is not None:
        index = enemy.on_block_broken_next_move_index
        state.enemy_forced_move_index = index
        state.enemy_move_index = index
        state.enemy_override_move = None
        state.enemy_attack = sum(
            _enemy_attack_hit_value(state, effect)
            for effect in enemy.scripted_moves[index].effects
            if _is_enemy_player_attack(effect))


def _trigger_zero_hit_attack_status(state: GameState, target: Target,
                                    *, attack: bool) -> None:
    if target in (Target.ENEMY, Target.ALL_ENEMIES) and state.enemy_hp > 0:
        _trigger(state, Trigger.ENEMY_NORMAL_DAMAGE_RECEIVED,
                 trigger_amount=0, from_attack=attack)


def _resolve(state: GameState, effect: Effect, *, attack: bool = False,
             card_effect: bool = False, card: CardDefinition | None = None,
             was_retained_last_turn: bool = False,
             orb_index: int | None = None, x_energy: int | None = None,
             chosen_hand_indices: tuple[int, ...] | None = None,
             chosen_discard_index: int | None = None,
             chosen_discard_indices: tuple[int, ...] | None = None,
             chosen_other_enemy_index: int | None = None,
             snapshot_amount: EffectSnapshot | None = None,
             fixed_damage: int | None = None,
             hand_was_nonempty_before_effects: bool | None = None,
             previous_defeated_targets: set[int] | None = None,
             defeated_targets: set[int] | None = None,
             potion_draw_pending: bool = False) -> bool | None:
    if effect.excludes_character is not None and state.character == effect.excludes_character:
        return None
    if effect.target == Target.ALL_PLAYERS:
        effect = replace(effect, target=Target.PLAYER)
    if (effect.target == Target.ANY_PLAYER
            and effect.type in (EffectType.CLEAR_WEAK, EffectType.CLEAR_VULNERABLE)):
        effect = replace(effect, target=Target.PLAYER)
    if effect.target == Target.ENEMY_ROW and len(state.enemy_members) <= 1:
        effect = replace(effect, target=Target.ENEMY)
    if effect.target == Target.SUMMONER:
        index = state.enemy_summoner_index
        if index is None or index not in state.living_enemy_indices():
            return None
        with _target_enemy(state, index):
            return _resolve(state, replace(effect, target=Target.ENEMY),
                            attack=attack, card_effect=card_effect, card=card,
                            was_retained_last_turn=was_retained_last_turn,
                            orb_index=orb_index, x_energy=x_energy,
                            chosen_hand_indices=chosen_hand_indices,
                            chosen_discard_index=chosen_discard_index,
                            chosen_discard_indices=chosen_discard_indices,
                            snapshot_amount=snapshot_amount, fixed_damage=fixed_damage,
                            hand_was_nonempty_before_effects=hand_was_nonempty_before_effects,
                            defeated_targets=defeated_targets,
                            potion_draw_pending=potion_draw_pending)
    if ((effect.target in (Target.OTHER_ENEMIES, Target.OTHER_ATTACKING_ENEMIES)
         or (len(state.enemy_members) > 1 and effect.target in (
             Target.ALL_ENEMIES, Target.ENEMY_ROW)))
            and effect.type in (
            EffectType.DEAL_DAMAGE, EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE,
            EffectType.DEAL_DAMAGE_EQUAL_BLOCK,
            EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE,
            EffectType.DEAL_DAMAGE_PER_RESOURCE,
            EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED,
            EffectType.DEAL_DAMAGE_PER_ORB,
            EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND,
            EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED,
            EffectType.DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT,
            EffectType.APPLY_WEAK, EffectType.APPLY_VULNERABLE,
            EffectType.APPLY_POISON, EffectType.MULTIPLY_POISON,
            EffectType.PROC_POISON, EffectType.HEAL,
            EffectType.GAIN_BLOCK, EffectType.GAIN_STRENGTH,
            EffectType.APPLY_POWER)):
        killed_enemy = False
        source_row = state.enemy_row
        source_index = state.active_enemy_index
        for index in state.living_enemy_indices():
            with _target_enemy(state, index):
                if (effect.target == Target.ENEMY_ROW
                        and state.enemy_row != source_row
                        and index != state.boss_enemy_index):
                    continue
                if effect.target in (Target.OTHER_ENEMIES,
                                     Target.OTHER_ATTACKING_ENEMIES) and index == source_index:
                    continue
                if (effect.target == Target.OTHER_ATTACKING_ENEMIES
                        and not _enemy_intended_hit_count(state)):
                    continue
                killed_enemy = bool(_resolve(state, replace(effect, target=Target.ENEMY),
                         attack=attack, card_effect=card_effect, card=card,
                         was_retained_last_turn=was_retained_last_turn,
                         orb_index=orb_index, x_energy=x_energy,
                         chosen_hand_indices=chosen_hand_indices,
                         chosen_discard_index=chosen_discard_index,
                         chosen_discard_indices=chosen_discard_indices,
                         snapshot_amount=snapshot_amount, fixed_damage=fixed_damage,
                         hand_was_nonempty_before_effects=hand_was_nonempty_before_effects,
                         defeated_targets=defeated_targets,
                         potion_draw_pending=potion_draw_pending)) or killed_enemy
        return killed_enemy
    if state.shivs < effect.min_shivs:
        return
    if effect.requires_stance is not None and state.stance != effect.requires_stance:
        return
    if effect.excludes_stance is not None and state.stance == effect.excludes_stance:
        return
    if effect.requires_stance_changed_this_turn and not state.stance_changed_this_turn:
        return
    if effect.requires_enemy_attacking and not _enemy_intended_hit_count(state):
        return
    if effect.max_hand_size is not None and len(state.hand) > effect.max_hand_size:
        return
    if effect.requires_enemy_dead and state.enemy_hp > 0:
        return
    if effect.requires_previous_damage_kill and (
            not previous_defeated_targets
            or _qualifying_defeat_target(state, previous_defeated_targets, effect) is None):
        return
    if effect.requires_retained_last_turn and not was_retained_last_turn:
        return
    if (effect.requires_nonempty_hand_before_effects
            and not (len(state.hand) > 0 if hand_was_nonempty_before_effects is None
                     else hand_was_nonempty_before_effects)):
        return
    if (effect.max_attacks_in_hand is not None
            and sum(state.cards[key].is_attack for key in state.hand)
            > effect.max_attacks_in_hand):
        return
    if (effect.max_enemy_roll is not None
            and (state.enemy_roll == 0 or state.enemy_roll > effect.max_enemy_roll)):
        return
    if effect.min_enemy_roll is not None and state.enemy_roll < effect.min_enemy_roll:
        return
    if (effect.target in (Target.CHOSEN_ENEMY, Target.CHOSEN_ENEMY_ROW)
            and not state.living_enemy_indices()):
        return
    if (card_effect and attack and state.enemy_hp > 0
            and effect.target in (Target.ENEMY, Target.ALL_ENEMIES,
                                  Target.ENEMY_ROW)):
        _trigger(state, Trigger.ATTACK_EFFECT_TARGETED_ENEMY)
    if (effect.target in (Target.CHOSEN_ENEMY, Target.CHOSEN_ENEMY_ROW)
            and effect.x_repeat_per_energy):
        state.pending_enemy_target_effects.append(PendingEnemyTargetEffect(
            effect, attack=attack, card=card, card_effect=card_effect,
            was_retained_last_turn=was_retained_last_turn,
            played_cost=state.current_play_cost if card_effect else None,
            card_play_id=state.current_card_play_id, x_energy=x_energy))
        return
    if effect.x_repeat_per_energy:
        if x_energy is None:
            raise ValueError("X repetition requires chosen Energy")
        repeated = replace(effect, x_repeat_per_energy=0, x_bonus_repeats=0,
                           zero_hit_attack_status=False)
        hits = (effect.x_repeat_per_energy * _effective_x_energy(state, x_energy)
                + effect.x_bonus_repeats)
        if hits == 0 and effect.zero_hit_attack_status:
            _trigger_zero_hit_attack_status(state, effect.target, attack=attack)
        killed_enemy = False
        for _ in range(hits):
            if state.terminal:
                break
            hit_killed_enemy = _resolve(
                state, repeated, attack=attack, card_effect=card_effect,
                card=card, was_retained_last_turn=was_retained_last_turn,
                orb_index=orb_index, x_energy=x_energy,
                defeated_targets=defeated_targets)
            killed_enemy = killed_enemy or bool(hit_killed_enemy)
        return killed_enemy
    if effect.x_amount_per_energy:
        if x_energy is None:
            raise ValueError("X amount scaling requires chosen Energy")
        effect = replace(effect, amount=(effect.amount + effect.x_amount_per_energy
                                         * _effective_x_energy(state, x_energy)),
                         x_amount_per_energy=0)
    if len(state.orbs) < effect.min_orbs:
        return
    if effect.type == EffectType.PLAY_VIRTUAL_ATTACK and effect.target == Target.CHOSEN_ENEMY:
        for _ in range(effect.amount):
            state.pending_enemy_target_effects.append(PendingEnemyTargetEffect(
                replace(effect, amount=1), card_play_id=state.current_card_play_id))
        return
    if effect.type == EffectType.THROW_ALL_SHIVS and effect.target == Target.CHOSEN_ENEMY:
        for _ in range(state.shivs):
            state.pending_enemy_target_effects.append(PendingEnemyTargetEffect(
                effect, card_play_id=state.current_card_play_id))
        return
    if effect.target in (Target.CHOSEN_ENEMY, Target.CHOSEN_ENEMY_ROW):
        state.pending_enemy_target_effects.append(PendingEnemyTargetEffect(
            effect, attack=attack, card=card, card_effect=card_effect,
            was_retained_last_turn=was_retained_last_turn,
            played_cost=state.current_play_cost if card_effect else None,
            card_play_id=state.current_card_play_id,
            x_energy=x_energy, snapshot_amount=snapshot_amount))
        return
    if isinstance(snapshot_amount, tuple):
        snapshot_amount = next((amount for index, amount in snapshot_amount
                                if index == state.active_enemy_index), None)
    if effect.type in (EffectType.DEAL_DAMAGE_PER_RESOURCE,
                       EffectType.GAIN_BLOCK_PER_RESOURCE):
        assert effect.repeat_resource is not None
        hits = _resource_amount(state, effect.repeat_resource)
        if (hits == 0 and effect.zero_hit_attack_status
                and effect.type == EffectType.DEAL_DAMAGE_PER_RESOURCE):
            _trigger_zero_hit_attack_status(state, effect.target, attack=attack)
        repeated = replace(effect, type=(EffectType.DEAL_DAMAGE
                                         if effect.type == EffectType.DEAL_DAMAGE_PER_RESOURCE
                                         else EffectType.GAIN_BLOCK), repeat_resource=None,
                           zero_hit_attack_status=False)
        killed_enemy = False
        for _ in range(hits):
            if state.enemy_hp <= 0 and effect.type == EffectType.DEAL_DAMAGE_PER_RESOURCE:
                break
            hit_killed_enemy = _resolve(
                state, repeated, attack=attack, card_effect=card_effect,
                card=card, was_retained_last_turn=was_retained_last_turn,
                defeated_targets=defeated_targets)
            killed_enemy = killed_enemy or bool(hit_killed_enemy)
        return killed_enemy
    if (effect.type in (EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED,
                        EffectType.DEAL_DAMAGE_PER_ORB,
                        EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND,
                        EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED,
                        EffectType.DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT)
            and effect.target in (Target.ENEMY, Target.ALL_ENEMIES)):
        hit_attack, hit_card = attack, card
        damage_kind = effect.damage_kind
        strength_multiplier = effect.strength_multiplier
        if effect.type == EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED:
            hits = state.last_hand_exhaust_count
        elif effect.type == EffectType.DEAL_DAMAGE_PER_ORB:
            hits = _orb_hit_count(state, effect)
            if hits == 0 and effect.zero_hit_attack_status:
                _trigger_zero_hit_attack_status(state, effect.target, attack=attack)
        elif effect.type == EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND:
            hits = sum(state.cards[key].is_skill for key in state.hand) + effect.extra_skill_hits
        elif effect.type == EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED:
            hits = _resource_amount(state, Resource.ATTACKS_PLAYED_THIS_TURN)
            damage_kind = DamageKind.NORMAL
        else:
            hits = _enemy_intended_hit_count(state)
            hit_attack, hit_card = False, None
            strength_multiplier = 1
        hit = Effect(EffectType.DEAL_DAMAGE, effect.amount, effect.target,
                     strength_multiplier=strength_multiplier, damage_kind=damage_kind)
        killed_enemy = False
        for _ in range(hits):
            if state.enemy_hp <= 0:
                break
            hit_killed_enemy = _resolve(state, hit, attack=hit_attack, card=hit_card,
                                        fixed_damage=snapshot_amount,
                                        defeated_targets=defeated_targets)
            killed_enemy = killed_enemy or bool(hit_killed_enemy)
        return killed_enemy
    elif (effect.type == EffectType.PLAY_VIRTUAL_ATTACK
            and effect.target in (Target.ENEMY, Target.ALL_ENEMIES)):
        assert effect.card is not None
        for _ in range(effect.amount):
            if state.terminal:
                break
            _play_virtual_attack(state, effect.card)
    elif (effect.type == EffectType.THROW_ALL_SHIVS
            and effect.target in (Target.ENEMY, Target.ALL_ENEMIES)):
        assert effect.card is not None
        for _ in range(state.shivs):
            if state.enemy_hp <= 0:
                break
            _use_shiv(state, effect.card, bonus_damage=effect.amount)
    elif (effect.type in (EffectType.DEAL_DAMAGE, EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE,
                          EffectType.DEAL_DAMAGE_EQUAL_BLOCK,
                          EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE)
            and effect.target in (Target.ENEMY, Target.ALL_ENEMIES,
                                  Target.ENEMY_ROW)):
        enemy_hp_before = state.enemy_hp
        damage = (fixed_damage if fixed_damage is not None else
                  _outgoing_damage(state, effect, attack=attack, card=card,
                                   was_retained_last_turn=was_retained_last_turn))
        if effect.damage_kind == DamageKind.NORMAL:
            caps = (power.incoming_normal_damage_cap
                    for key, power in state.enemy_power_definitions.items()
                    if state.enemy_power_stacks.get(key, 0) > 0
                    and power.incoming_normal_damage_cap is not None)
            damage = min((damage, *caps))
        if any(power.negate_incoming_damage
               and state.enemy_power_stacks.get(key, 0) > 0
               for key, power in state.enemy_power_definitions.items()):
            damage = 0
        block_before = state.enemy_block
        lost_hp = max(0, damage - block_before)
        state.enemy_block = max(0, state.enemy_block - damage)
        block_broken = block_before > 0 and state.enemy_block == 0
        budgets = [key for key, power in state.enemy_power_definitions.items()
                   if power.enemy_hp_loss_budget and key in state.enemy_power_stacks]
        if budgets:
            lost_hp = min(lost_hp, *(state.enemy_power_stacks[key] for key in budgets))
            for key in budgets:
                state.enemy_power_stacks[key] -= lost_hp
        state.enemy_hp = max(0, state.enemy_hp - lost_hp)
        actual_hp_lost = enemy_hp_before - state.enemy_hp
        if actual_hp_lost:
            _react_to_first_enemy_hp_loss(state)
            _trigger(state, Trigger.ENEMY_HP_LOST, trigger_amount=actual_hp_lost)
            _trigger(state, Trigger.ENEMY_DAMAGE_HP_LOST,
                     trigger_amount=actual_hp_lost)
            if attack and effect.damage_kind == DamageKind.NORMAL:
                _trigger(state, Trigger.ENEMY_ATTACK_HP_LOST,
                         trigger_amount=actual_hp_lost)
            if effect.damage_kind == DamageKind.NORMAL and state.enemy_hp > 0:
                _trigger(state, Trigger.ENEMY_NONLETHAL_NORMAL_HP_LOST,
                         trigger_amount=actual_hp_lost)
        if block_broken:
            _trigger(state, Trigger.ENEMY_BLOCK_BROKEN,
                     trigger_amount=block_before)
            _react_to_enemy_block_broken(state)
        if effect.damage_kind == DamageKind.NORMAL:
            _trigger(state, Trigger.ENEMY_NORMAL_DAMAGE_RECEIVED,
                     trigger_amount=damage, from_attack=attack)
        if effect.gain_block_equal_enemy_hp_lost:
            _gain_player_block(state, actual_hp_lost)
        if attack and effect.damage_kind == DamageKind.NORMAL:
            _trigger(state, Trigger.PLAYER_NORMAL_ATTACK)
        if 0 < lost_hp < state.enemy_hp + lost_hp and state.enemy_curl_up:
            state.enemy_block += state.enemy_curl_up
            state.enemy_curl_up = 0
            if state.enemy_curl_up_power_key is not None:
                state.enemy_power_stacks.pop(state.enemy_curl_up_power_key, None)
                state.enemy_curl_up_power_key = None
        _recover_enemy_from_first_defeat(state)
        killed_enemy = (enemy_hp_before > 0 and state.enemy_hp == 0
                        and (not state.enemy_pending_lethal_move
                             or (state.enemy_definition is not None
                                 and state.enemy_definition.lethal_phase_counts_as_kill)))
        if killed_enemy and defeated_targets is not None:
            defeated_targets.add(state.active_enemy_index)
        return killed_enemy
    elif effect.type == EffectType.DEAL_DAMAGE and effect.target == Target.PLAYER:
        if card_effect and _active_power_has(state, "zero_non_hp_loss_damage"):
            return False
        incoming = effect.amount
        if attack:
            incoming += state.enemy_strength + _enemy_attack_power_bonus(state)
            if state.enemy_weak and state.player_vulnerable:
                pass  # The two statuses cancel for this attack.
            elif state.enemy_weak:
                incoming = max(0, incoming - 1)
            elif state.player_vulnerable:
                incoming *= 2
        damage = max(0, incoming - state.block)
        state.block = max(0, state.block - incoming)
        lost_hp = _lose_player_hp(state, damage, from_damage=True)
        if attack and effect.damage_kind != DamageKind.THORNS and lost_hp:
            _trigger(state, Trigger.ENEMY_HP_DAMAGE_DEALT)
    elif (effect.type == EffectType.GAIN_BLOCK
          and effect.target in (Target.SELF, Target.PLAYER, Target.ANY_PLAYER)):
        tagged_bonus = (sum(state.card_block_bonuses.get(tag, 0) for tag in card.tags)
                        if card_effect and card is not None else 0)
        _gain_player_block(state, max(0, effect.amount + effect.bonus_per_orb * len(state.orbs)
                                      + (state.player_dexterity if card_effect and not effect.ignore_card_dexterity else 0)
                                      + tagged_bonus))
    elif effect.type == EffectType.GAIN_BLOCK_PER_ATTACKING_ENEMY and effect.target == Target.SELF:
        for _ in range(_attacking_enemy_count(state)):
            _gain_player_block(state, max(0, effect.amount + (state.player_dexterity if card_effect else 0)))
    elif effect.type == EffectType.GAIN_BLOCK_PER_CARD_IN_HAND and effect.target == Target.SELF:
        for _ in tuple(state.hand):
            _gain_player_block(state, max(0, effect.amount +
                                          (state.player_dexterity if card_effect else 0)))
    elif effect.type == EffectType.GAIN_SHIV and effect.target == Target.SELF:
        gained = effect.amount + effect.per_hand_discard * state.last_hand_discard_count
        if not gained:
            return
        from .content.board_game.relics.shivs import RELIC as SHIVS
        if all(relic.key != SHIVS.key for relic in state.relics):
            state.relics += (SHIVS,)
            state.relic_uses.append(0)
        state.shivs += gained
    elif effect.type == EffectType.GAIN_MIRACLES and effect.target == Target.SELF:
        if not effect.amount:
            return
        from .content.board_game.relics.miracles import RELIC as MIRACLES
        if all(relic.key != MIRACLES.key for relic in state.relics):
            state.relics += (MIRACLES,)
            state.relic_uses.append(0)
        surplus = max(0, state.miracles + effect.amount - 5)
        state.miracles = min(5, state.miracles + effect.amount)
        if (card_effect and not state.resolving_autoplay_card
                and not state.pending_card_options_autoplay):
            _gain_energy(state, surplus)
    elif effect.type == EffectType.CHOOSE_CARD_OPTION and effect.target == Target.SELF:
        required = effect.required_living_enemy_index
        if required is None or required in state.living_enemy_indices():
            state.pending_card_options = effect.options
            state.pending_card_options_enemy_index = state.active_enemy_index
    elif effect.type == EffectType.RESOLVE_FACING_EFFECTS and effect.target == Target.SELF:
        if effect.amount in state.living_enemy_indices():
            with _target_enemy(state, effect.amount):
                enemy = state.enemy_definition
                if (enemy is not None and enemy.facing_effects_by_move
                        and state.enemy_move_index < len(enemy.facing_effects_by_move)):
                    for facing_effect in enemy.facing_effects_by_move[state.enemy_move_index]:
                        _resolve(state, facing_effect)
    elif effect.type == EffectType.LOSE_ENERGY and effect.target == Target.SELF:
        state.energy = max(0, state.energy - effect.amount)
    elif effect.type == EffectType.GAIN_SHIV_DAMAGE_BONUS and effect.target == Target.SELF:
        state.shiv_damage_bonus += effect.amount
    elif effect.type == EffectType.GAIN_BLOCK_IF_DISCARDED_THIS_TURN and effect.target == Target.SELF:
        if state.cards_discarded_this_turn:
            _gain_player_block(state, max(0, effect.amount + (state.player_dexterity if card_effect else 0)))
    elif effect.type == EffectType.GAIN_BLOCK_PER_HAND_EXHAUSTED and effect.target == Target.SELF:
        per_card = (snapshot_amount if snapshot_amount is not None else
                    max(0, effect.amount + (state.player_dexterity if card_effect else 0)))
        _gain_player_block(state, state.last_hand_exhaust_count * per_card)
    elif (effect.type == EffectType.GAIN_BLOCK
          and effect.target in (Target.ENEMY, Target.ALL_ENEMIES)):
        state.enemy_block += (effect.amount
                              + effect.bonus_per_resource_unit
                              * _resource_amount(state, effect.scaling_resource)
                              if effect.scaling_resource is not None
                              else effect.amount)
    elif effect.type == EffectType.LOSE_BLOCK and effect.target in (Target.SELF, Target.PLAYER):
        state.block = max(0, state.block - effect.amount)
    elif effect.type == EffectType.CLEAR_BLOCK:
        if effect.target == Target.ENEMY:
            state.enemy_block = 0
        else:
            state.block = 0
    elif effect.type == EffectType.CLEAR_ALL_ENEMY_POWERS and effect.target == Target.ENEMY:
        state.enemy_power_stacks.clear()
        state.enemy_power_definitions.clear()
        state.enemy_power_turn_ends_remaining.clear()
        state.enemy_strength = 0
        state.enemy_weak = 0
        state.enemy_vulnerable = 0
        state.enemy_poison = 0
        state.enemy_ritual = 0
        state.enemy_curl_up = 0
        state.enemy_curl_up_power_key = None
        state.enemy_barricade = False
    elif effect.type == EffectType.CHANNEL_ORB and effect.target == Target.SELF:
        assert effect.orb is not None
        for _ in range(effect.amount):
            if state.orb_slots == 0:
                break
            if (len(state.orbs) < state.orb_slots
                    and effect.orb.max_count_with_empty_slots is not None
                    and sum(orb.key == effect.orb.key for orb in state.orbs)
                    >= effect.orb.max_count_with_empty_slots):
                continue
            if len(state.orbs) == state.orb_slots:
                oldest = state.orbs.pop(0)
                _resolve_orb_effects(state, oldest, evoke=True)
            state.orbs.append(effect.orb)
    elif effect.type == EffectType.INCREASE_ORB_SLOTS and effect.target == Target.SELF:
        state.orb_slots += effect.amount
    elif effect.type == EffectType.ENSURE_MIN_ORB_SLOTS and effect.target == Target.SELF:
        state.orb_slots = max(state.orb_slots, effect.amount)
    elif effect.type == EffectType.EVOKE_ORB and effect.target == Target.CHOSEN_ORB:
        if orb_index is not None and effect.amount > 0:
            orb = state.orbs.pop(orb_index)
            for _ in range(effect.amount):
                _resolve_orb_effects(state, orb, evoke=True)
    elif effect.type == EffectType.RECURSE_ORB and effect.target == Target.CHOSEN_ORB:
        if orb_index is not None:
            orb = state.orbs.pop(orb_index)
            _resolve_orb_effects(state, orb, evoke=True)
            state.orbs.append(orb)
    elif effect.type in (EffectType.REMOVE_ALL_ORBS, EffectType.EVOKE_ALL_ORBS) and effect.target == Target.SELF:
        orb_count = len(state.orbs)
        if effect.type == EffectType.EVOKE_ALL_ORBS:
            while state.orbs:
                _resolve_orb_effects(state, state.orbs.pop(0), evoke=True)
        else:
            state.orbs.clear()
        for per_orb_effect in effect.per_orb_effects:
            _resolve(state, replace(per_orb_effect,
                                    amount=per_orb_effect.amount * orb_count))
    elif effect.type == EffectType.GAIN_ORB_PASSIVE_BONUS and effect.target == Target.SELF:
        state.orb_passive_bonus += effect.amount
    elif effect.type == EffectType.GAIN_ORB_EVOKE_BONUS and effect.target == Target.SELF:
        state.orb_evoke_bonus += effect.amount
    elif effect.type == EffectType.GAIN_ORB_TYPE_PASSIVE_BONUS and effect.target == Target.SELF:
        assert effect.orb is not None
        state.orb_type_passive_bonuses[effect.orb.key] = (
            state.orb_type_passive_bonuses.get(effect.orb.key, 0) + effect.amount
        )
    elif effect.type == EffectType.GAIN_ORB_TYPE_EVOKE_BONUS and effect.target == Target.SELF:
        assert effect.orb is not None
        state.orb_type_evoke_bonuses[effect.orb.key] = (
            state.orb_type_evoke_bonuses.get(effect.orb.key, 0) + effect.amount
        )
    elif effect.type == EffectType.ATTACH_CARD_TO_ENEMY and effect.target == Target.ENEMY:
        if card is None or effect.power is None:
            raise ValueError("card attachment needs its source card and power")
        if any(power_key == effect.power.key for power_key, _ in state.enemy_attached_cards):
            return
        if any(power_key == effect.power.key
               for index, member in enumerate(state.enemy_members)
               if index != state.active_enemy_index
               for power_key, _ in member.attached_cards):
            return
        _resolve(state, Effect(EffectType.APPLY_POWER, effect.amount, Target.ENEMY,
                               power=effect.power))
        state.enemy_attached_cards.append((effect.power.key, card.key))
        state.current_play_attached = True
    elif effect.type == EffectType.APPLY_POWER and effect.target in (Target.SELF, Target.PLAYER,
                                                                     Target.ENEMY):
        assert effect.power is not None
        if (effect.target == Target.ENEMY
                and effect.power.status_effect == EffectType.APPLY_WEAK
                and _enemy_prevents_weak(state)):
            return
        player_target = effect.target in (Target.SELF, Target.PLAYER)
        definitions = (state.player_power_definitions if player_target
                       else state.enemy_power_definitions)
        if (effect.power.reapply_stacks is not None
                and effect.power.key in definitions):
            stacks = state.power_stacks if player_target else state.enemy_power_stacks
            stacks[effect.power.key] = effect.power.reapply_stacks
            return
        if effect.power.tracks_player_dexterity:
            if effect.target == Target.ENEMY:
                raise ValueError("player Dexterity power requires player target")
            state.player_power_definitions[effect.power.key] = effect.power
            state.player_dexterity = min(999, max(-999,
                                                 state.player_dexterity + effect.amount))
            _sync_dexterity_power(state)
            return
        if effect.amount:
            stacks = state.power_stacks if player_target else state.enemy_power_stacks
            existing = stacks.get(effect.power.key, 0)
            pending = (state.pending_power_stacks.get(effect.power.key, 0)
                       if player_target and effect.power.defer_stacks_until_end_turn
                       else 0)
            if effect.power.min_stacks is not None:
                total = max(effect.power.min_stacks,
                            effect.amount if effect.power.replace_stacks_on_apply
                            else existing + effect.amount)
                if effect.power.max_stacks is not None:
                    total = min(effect.power.max_stacks, total)
                applied = total - existing
            else:
                applied = (min(effect.amount, effect.power.max_stacks)
                           if effect.power.replace_stacks_on_apply
                           and effect.power.max_stacks is not None else
                           effect.amount if effect.power.max_stacks is None else
                           min(effect.amount, max(0, effect.power.max_stacks - existing - pending)))
            if applied == 0:
                return
            if player_target and effect.power.defer_stacks_until_end_turn:
                state.pending_power_stacks[effect.power.key] = pending + applied
            else:
                stacks[effect.power.key] = (total if effect.power.replace_stacks_on_apply
                                            and effect.power.min_stacks is not None else
                                            applied if effect.power.replace_stacks_on_apply
                                            else existing + applied)
            if player_target:
                if effect.power.min_stacks is not None and not stacks[effect.power.key]:
                    stacks.pop(effect.power.key)
                    state.player_power_definitions.pop(effect.power.key, None)
                else:
                    state.player_power_definitions[effect.power.key] = effect.power
                if effect.power.prevent_hp_loss:
                    source_key = card.key if card_effect and card is not None else None
                    state.hp_loss_prevention_sources.append((effect.power, source_key, applied))
            else:
                if effect.power.min_stacks is not None and not stacks[effect.power.key]:
                    stacks.pop(effect.power.key)
                    state.enemy_power_definitions.pop(effect.power.key, None)
                else:
                    state.enemy_power_definitions[effect.power.key] = effect.power
                if effect.power.enemy_turn_ends_to_expire is not None:
                    state.enemy_power_turn_ends_remaining[effect.power.key] = (
                        effect.power.enemy_turn_ends_to_expire)
            if effect.target == Target.ENEMY and any(
                nested.type == EffectType.GAIN_CURL_UP for nested in effect.power.stack_effects
            ):
                state.enemy_curl_up_power_key = effect.power.key
            if not effect.power.defer_stacks_until_end_turn:
                for stack_effect in effect.power.stack_effects:
                    _resolve(state, replace(stack_effect, amount=stack_effect.amount * applied))
                if effect.power.status_effect is not None:
                    _resolve(state, Effect(effect.power.status_effect, applied,
                                           Target.PLAYER if player_target else Target.ENEMY))
    elif effect.type == EffectType.APPLY_TIMED_POWER and effect.target == Target.SELF:
        assert effect.power is not None
        state.player_power_definitions[effect.power.key] = effect.power
        source_key = card.key if card_effect and card is not None else None
        state.timed_power_instances.append((effect.power, effect.amount, source_key))
    elif effect.type == EffectType.REMOVE_POWER and effect.target in (Target.SELF, Target.PLAYER,
                                                                      Target.ENEMY):
        assert effect.power is not None
        stacks = (state.power_stacks if effect.target in (Target.SELF, Target.PLAYER)
                  else state.enemy_power_stacks)
        definitions = (state.player_power_definitions if effect.target in (Target.SELF, Target.PLAYER)
                       else state.enemy_power_definitions)
        stacks.pop(effect.power.key, None)
        definitions.pop(effect.power.key, None)
        if effect.target == Target.ENEMY:
            state.enemy_power_turn_ends_remaining.pop(effect.power.key, None)
        if effect.power.tracks_player_dexterity:
            state.player_dexterity = 0
        if effect.power.status_effect in (EffectType.APPLY_WEAK,
                                          EffectType.APPLY_VULNERABLE):
            if effect.target in (Target.SELF, Target.PLAYER):
                if effect.power.status_effect == EffectType.APPLY_WEAK:
                    state.player_weak = 0
                else:
                    state.player_vulnerable = 0
            elif effect.power.status_effect == EffectType.APPLY_WEAK:
                state.enemy_weak = 0
            else:
                state.enemy_vulnerable = 0
        if effect.target == Target.SELF and effect.power.prevent_hp_loss:
            state.hp_loss_prevention_sources = [
                entry for entry in state.hp_loss_prevention_sources
                if entry[0].key != effect.power.key
            ]
    elif effect.type == EffectType.SET_HP_LOSS_CAP and effect.target == Target.SELF:
        if state.player_hp_loss_cap_remaining is None:
            state.player_hp_loss_cap_remaining = max(
                0, effect.amount - state.player_hp_lost_this_turn)
    elif effect.type == EffectType.CLEAR_HP_LOSS_CAP and effect.target == Target.SELF:
        state.player_hp_loss_cap_remaining = None
        for key, power in tuple(state.player_power_definitions.items()):
            if any(stack.type == EffectType.SET_HP_LOSS_CAP for stack in power.stack_effects):
                state.power_stacks.pop(key, None)
    elif effect.type == EffectType.GAIN_CURL_UP and effect.target == Target.ENEMY:
        state.enemy_curl_up += effect.amount
    elif effect.type == EffectType.GAIN_RITUAL and effect.target == Target.ENEMY:
        state.enemy_ritual += effect.amount
    elif effect.type == EffectType.DEFEAT_SELF and effect.target == Target.ENEMY:
        state.enemy_hp = 0
        state.enemy_pending_lethal_move = False
        _recover_enemy_from_first_defeat(state)
    elif effect.type == EffectType.ESCAPE and effect.target == Target.ENEMY:
        stolen = sum(state.enemy_power_stacks.get(key, 0)
                     * power.escape_gold_loss_per_stack
                     for key, power in state.enemy_power_definitions.items())
        state.player_gold = max(0, state.player_gold - stolen)
        state.enemy_escaped = True
        _trigger(state, Trigger.ENEMY_ESCAPE)
    elif effect.type == EffectType.DEFEAT_ENEMY_IF_HP_AT_MOST and effect.target == Target.ENEMY:
        if 0 < state.enemy_hp <= effect.amount:
            state.enemy_hp = 0
            _recover_enemy_from_first_defeat(state)
    elif effect.type == EffectType.REMOVE_BLOCK and effect.target == Target.ENEMY:
        block_before = state.enemy_block
        state.enemy_block = 0
        if block_before > 0:
            _trigger(state, Trigger.ENEMY_BLOCK_BROKEN,
                     trigger_amount=block_before)
            _react_to_enemy_block_broken(state)
    elif effect.type == EffectType.GAIN_BLOCK_PER_ATTACK_IN_HAND and effect.target == Target.SELF:
        amount = max(0, effect.amount + (state.player_dexterity if card_effect else 0))
        attack_count = sum(state.cards[key].is_attack for key in state.hand)
        for _ in range(attack_count):
            _gain_player_block(state, amount)
    elif effect.type == EffectType.GAIN_BLOCK_IF_LAST_DISCARD_COST_ZERO and effect.target == Target.SELF:
        if (state.discard_pile and
                state.cards[state.discard_pile[-1]].cost == 0):
            _gain_player_block(state, max(0, effect.amount + (state.player_dexterity if card_effect else 0)))
    elif effect.type == EffectType.GAIN_BLOCK_IF_NO_BLOCK and effect.target == Target.SELF:
        if state.block == 0:
            _gain_player_block(state, effect.amount)
    elif effect.type == EffectType.HEAL and effect.target == Target.SELF:
        state.player_hp = min(state.player_max_hp, state.player_hp + effect.amount)
    elif (effect.type == EffectType.HEAL
          and effect.target in (Target.ENEMY, Target.ALL_ENEMIES)):
        amount = (effect.amount
                  + effect.bonus_per_resource_unit
                  * _resource_amount(state, effect.scaling_resource)
                  if effect.scaling_resource is not None else effect.amount)
        state.enemy_hp = min(state.enemy_max_hp, state.enemy_hp + amount)
    elif effect.type == EffectType.HEAL_TO_HP and effect.target == Target.SELF:
        state.player_hp = min(state.player_max_hp, max(state.player_hp, effect.amount))
    elif effect.type == EffectType.SET_MAX_HP and effect.target == Target.SELF:
        state.player_max_hp = effect.amount
        state.player_hp = min(state.player_hp, state.player_max_hp)
    elif effect.type == EffectType.GAIN_GOLD and effect.target == Target.SELF:
        if not state.prevent_gold_gain:
            state.player_gold += effect.amount
    elif effect.type == EffectType.PREVENT_GOLD_GAIN and effect.target == Target.SELF:
        state.prevent_gold_gain = True
    elif effect.type == EffectType.GAIN_RANDOM_POTIONS and effect.target == Target.SELF:
        if not any(relic.prevents_potion_obtain for relic in state.relics):
            from .potion_deck import draw_potion_key, potion_from_draw_key

            for _ in range(effect.amount):
                key, state.potion_deck = draw_potion_key(state.potion_deck)
                potion = potion_from_draw_key(state.potion_catalog, key)
                if potion_draw_pending or len(state.potions) >= state.potion_capacity:
                    state.pending_potions.append(potion)
                else:
                    state.potions.append(potion)
    elif (effect.type == EffectType.GAIN_ENERGY
          and effect.target in (Target.SELF, Target.ANY_PLAYER)):
        _gain_energy(state, effect.amount +
                     effect.per_hand_discard * state.last_hand_discard_count)
    elif effect.type == EffectType.CHANGE_STANCE and effect.target == Target.SELF:
        assert effect.stance is not None
        if state.stance != effect.stance:
            _gain_energy(state, STANCE_RULES[state.stance].exit_energy)
            state.stance = effect.stance
            state.stance_changed_this_turn = True
            _trigger(state, Trigger.STANCE_CHANGED)
    elif effect.type == EffectType.DISCARD_ANY_HAND and effect.target == Target.SELF:
        indices = chosen_hand_indices or ()
        if len(indices) > effect.amount:
            raise ValueError("too many chosen discard cards")
        state.last_hand_discard_count = len(indices)
        if indices:
            _discard_chosen_hand(state, indices, sort_by_cost_desc=True)
    elif effect.type == EffectType.GAIN_ENERGY_IF_DISCARDED_THIS_TURN and effect.target == Target.SELF:
        if state.cards_discarded_this_turn:
            _gain_energy(state, effect.amount)
    elif effect.type == EffectType.GAIN_ENERGY_PER_TURN and effect.target == Target.SELF:
        state.extra_energy_per_turn += effect.amount
    elif effect.type == EffectType.GAIN_ORB_LOOP and effect.target == Target.SELF:
        if effect.amount:
            state.orb_loops.append(effect.amount)
    elif effect.type == EffectType.MULTIPLY_ENERGY and effect.target == Target.SELF:
        state.energy = min(ENERGY_CAP, state.energy * effect.amount)
    elif effect.type == EffectType.DRAW_CARDS and effect.target == Target.SELF:
        _draw(state, effect.amount)
    elif effect.type == EffectType.DRAW_AND_QUEUE_PLAY and effect.target == Target.SELF:
        if effect.sequential_queued_play:
            state.autoplay_chain_remaining += effect.amount - 1
        if state.pending_autoplay_cards:
            state.autoplay_pool_stack += ((state.pending_autoplay_cards,
                                           state.pending_autoplay_exhaust,
                                           len(state.autoplay_queue)),)
            state.pending_autoplay_cards = ()
            state.pending_autoplay_exhaust = False
            state.autoplay_card_selected = False
        drawn = _draw(state, 1 if effect.sequential_queued_play else effect.amount)
        continuation = DrawResultContinuation(
            "queued_play", drawn, effect.amount, effect.exhaust_queued_played)
        if state.pending_draw_count:
            state.pending_draw_result_continuation = continuation
        else:
            _finish_draw_result(state, continuation)
    elif effect.type == EffectType.SCRY and effect.target == Target.SELF:
        if state.terminal:
            return
        if state.pending_scry_cards:
            raise ValueError("Scry choice is already pending")
        state.pending_scry_cards = tuple(reversed(state.draw_pile[-effect.amount:])) if effect.amount else ()
        if state.pending_scry_cards:
            _trigger(state, Trigger.SCRY)
    elif effect.type == EffectType.SEARCH_DRAW_TO_HAND and effect.target == Target.SELF:
        if state.pending_draw_search_count:
            raise ValueError("draw-pile search choice is already pending")
        if len(state.draw_pile) <= effect.amount:
            state.hand.extend(state.draw_pile)
            state.draw_pile.clear()
        else:
            state.pending_draw_search_count = effect.amount
    elif effect.type == EffectType.SEARCH_DRAW_TO_PLAY_TWICE and effect.target == Target.SELF:
        if state.pending_draw_double_play:
            raise ValueError("draw-pile double-play choice is already pending")
        state.pending_draw_double_play = any(
            _can_play_twice(state.cards[key])
            for key in state.draw_pile)
    elif effect.type == EffectType.SHUFFLE_DRAW_PILE and effect.target == Target.SELF:
        if state.pending_draw_search_count or state.pending_draw_double_play:
            state.pending_draw_shuffle = True
        else:
            _shuffle_draw_pile(state)
    elif effect.type == EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP and effect.target == Target.SELF:
        if state.hand:
            state.pending_hand_to_draw_top += 1
    elif effect.type == EffectType.DISCARD_CHOSEN_HAND and effect.target == Target.SELF:
        state.pending_discard_count = min(len(state.hand),
                                          state.pending_discard_count + effect.amount)
    elif effect.type == EffectType.DRAW_THEN_DISCARD_CHOICE and effect.target == Target.SELF:
        state.pending_draw_discard_choices += effect.amount
        _advance_draw_discard_choices(state)
    elif effect.type == EffectType.GAIN_CHOSEN_RETAIN and effect.target == Target.SELF:
        state.chosen_retain_capacity += effect.amount
    elif effect.type == EffectType.GAIN_TEMP_CHOSEN_RETAIN and effect.target == Target.SELF:
        state.temporary_chosen_retain_capacity += effect.amount
    elif effect.type == EffectType.GAIN_TEMP_RETAIN_ALL and effect.target == Target.SELF:
        state.temporary_retain_all = True
    elif effect.type == EffectType.DRAW_ONE_GAIN_BLOCK_IF_SKILL and effect.target == Target.SELF:
        drawn = _draw(state, 1)
        continuation = DrawResultContinuation("skill_block", drawn, effect.amount)
        if state.pending_draw_count:
            state.pending_draw_result_continuation = continuation
        else:
            _finish_draw_result(state, continuation)
    elif effect.type == EffectType.DRAW_TO_HAND_SIZE and effect.target == Target.SELF:
        _draw(state, max(0, effect.amount - len(state.hand)))
    elif effect.type == EffectType.REROLL_DIE and effect.target == Target.SELF:
        if state.die_roll_locked:
            raise ValueError("die can only be rerolled before lock")
        _choose_enemy_move(state)
        state.initial_die_roll = state.enemy_roll
    elif effect.type == EffectType.REROLL_ENEMY_DIE and effect.target == Target.ENEMY:
        _choose_enemy_move(state)
        state.initial_die_roll = state.enemy_roll
        _apply_enemy_intent_effects(state)
    elif effect.type in (EffectType.ADJUST_DIE_UP, EffectType.ADJUST_DIE_DOWN):
        if state.die_roll_locked:
            raise ValueError("die can only be adjusted before lock")
        step = 1 if effect.type == EffectType.ADJUST_DIE_UP else -1
        adjusted = (state.initial_die_roll - 1 + step) % 6 + 1
        _set_enemy_move_for_roll(
            state, state.initial_die_roll if state.enemy_roll == adjusted else adjusted)
    elif effect.type == EffectType.GRANT_DIE_COPY_ANY and effect.target == Target.SELF:
        state.die_copy_any += effect.amount
    elif effect.type == EffectType.CLEAR_DIE_COPY_ANY and effect.target == Target.SELF:
        state.die_copy_any = 0
        for key, power in tuple(state.player_power_definitions.items()):
            if any(stack_effect.type == EffectType.GRANT_DIE_COPY_ANY
                   for stack_effect in power.stack_effects):
                state.power_stacks.pop(key, None)
    elif effect.type == EffectType.GRANT_DIE_COPY_TWO and effect.target == Target.SELF:
        state.die_copy_two += effect.amount
    elif effect.type == EffectType.CLEAR_DIE_COPY_TWO and effect.target == Target.SELF:
        state.die_copy_two = 0
        for key, power in tuple(state.player_power_definitions.items()):
            if any(stack_effect.type == EffectType.GRANT_DIE_COPY_TWO
                   for stack_effect in power.stack_effects):
                state.power_stacks.pop(key, None)
    elif effect.type == EffectType.GRANT_ATTACK_REPLAY and effect.target == Target.SELF:
        state.attack_replays += effect.amount
    elif effect.type == EffectType.GRANT_ATTACK_TRIPLE and effect.target == Target.SELF:
        state.triple_attack_replays += effect.amount
    elif effect.type == EffectType.CLEAR_ATTACK_REPLAY and effect.target == Target.SELF:
        removed = min(state.attack_replays, effect.amount or state.attack_replays)
        state.attack_replays -= removed
        unassigned = removed
        for key, power in tuple(state.player_power_definitions.items()):
            if any(stack_effect.type == EffectType.GRANT_ATTACK_REPLAY
                   for stack_effect in power.stack_effects):
                stacks = state.power_stacks.get(key, 0)
                spent = min(stacks, unassigned)
                unassigned -= spent
                remaining = stacks - spent
                if remaining:
                    state.power_stacks[key] = remaining
                else:
                    state.power_stacks.pop(key, None)
    elif effect.type == EffectType.CLEAR_ATTACK_TRIPLE and effect.target == Target.SELF:
        removed = min(state.triple_attack_replays,
                      effect.amount or state.triple_attack_replays)
        state.triple_attack_replays -= removed
        unassigned = removed
        for key, power in tuple(state.player_power_definitions.items()):
            if any(stack_effect.type == EffectType.GRANT_ATTACK_TRIPLE
                   for stack_effect in power.stack_effects):
                stacks = state.power_stacks.get(key, 0)
                spent = min(stacks, unassigned)
                unassigned -= spent
                remaining = stacks - spent
                if remaining:
                    state.power_stacks[key] = remaining
                else:
                    state.power_stacks.pop(key, None)
    elif effect.type == EffectType.GRANT_SKILL_REPLAY and effect.target == Target.SELF:
        state.skill_replays += effect.amount
    elif effect.type == EffectType.CLEAR_SKILL_REPLAY and effect.target == Target.SELF:
        removed = min(state.skill_replays, effect.amount or state.skill_replays)
        state.skill_replays -= removed
        unassigned = removed
        for key, power in tuple(state.player_power_definitions.items()):
            if any(stack_effect.type == EffectType.GRANT_SKILL_REPLAY
                   for stack_effect in power.stack_effects):
                stacks = state.power_stacks.get(key, 0)
                spent = min(stacks, unassigned)
                unassigned -= spent
                remaining = stacks - spent
                if remaining:
                    state.power_stacks[key] = remaining
                else:
                    state.power_stacks.pop(key, None)
    elif effect.type == EffectType.GAIN_ECHO_FORM and effect.target == Target.SELF:
        state.echo_form_stacks += effect.amount
    elif effect.type == EffectType.REFRESH_ECHO_FORM and effect.target == Target.SELF:
        state.echo_form_uses = effect.amount
    elif effect.type == EffectType.DISCARD_HAND_AND_DRAW and effect.target == Target.SELF:
        discarded = len(state.hand)
        selected = tuple(state.hand)
        _clear_hand(state)
        _on_manual_discard(state, selected)
        _draw(state, discarded)
    elif effect.type == EffectType.DISCARD_NON_RETAIN_HAND and effect.target == Target.SELF:
        indices = tuple(index for index, key in enumerate(state.hand)
                        if not state.cards[key].retain)
        if indices:
            _discard_chosen_hand(state, indices, sort_by_cost_desc=True)
    elif effect.type == EffectType.DRAW_PER_ORB_TYPE and effect.target == Target.SELF:
        _draw(state, effect.amount * len({orb.key for orb in state.orbs}))
    elif effect.type == EffectType.DRAW_PER_EXHAUST_CARD and effect.target == Target.SELF:
        _draw(state, effect.amount * len(state.exhaust_pile))
    elif effect.type == EffectType.DRAW_CARDS_IF_FIRST_PLAY and effect.target == Target.SELF:
        if state.cards_played_this_turn == 0:
            _draw(state, effect.amount)
    elif effect.type == EffectType.GAIN_DRAW_PER_TURN and effect.target == Target.SELF:
        state.extra_draw_per_turn += effect.amount
    elif effect.type == EffectType.PREVENT_DRAW and effect.target == Target.SELF:
        state.no_draw = True
    elif effect.type == EffectType.EXHAUST_DRAWN_CARD_IF_ENERGY and effect.target == Target.SELF:
        if card is None:
            raise ValueError("drawn-card exhaust requires the drawn card")
        if card.key in state.hand and state.energy >= effect.amount:
            state.energy -= effect.amount
            index = len(state.hand) - 1 - state.hand[::-1].index(card.key)
            _pop_hand(state, index)
            _exhaust_card(state, card.key)
    elif effect.type == EffectType.EXHAUST_CHOSEN_CARDS and effect.target == Target.SELF:
        if chosen_hand_indices is None:
            raise ValueError("chosen-card exhaust requires hand choices")
        keys = [state.hand[index] for index in chosen_hand_indices]
        for index in reversed(chosen_hand_indices):
            _pop_hand(state, index)
        for key in keys:
            _exhaust_card(state, key)
    elif (effect.type == EffectType.EXHAUST_CHOSEN_CARD_FOR_COST_ENERGY
          and effect.target == Target.SELF):
        if chosen_hand_indices is None or len(chosen_hand_indices) > 1:
            raise ValueError("cost-energy exhaust requires at most one hand choice")
        if chosen_hand_indices:
            index = chosen_hand_indices[0]
            key = state.hand[index]
            chosen_cost = (0 if index in state.free_hand_indices else
                           _effective_card_cost(state, state.cards[key],
                                                retained_last_turn=index in state.retained_hand_indices))
            _pop_hand(state, index)
            _exhaust_card(state, key)
            if chosen_cost == -1:
                state.energy = min(ENERGY_CAP, state.energy * 2)
            else:
                _gain_energy(state, chosen_cost)
    elif effect.type == EffectType.EXHAUST_HAND and effect.target == Target.SELF:
        keys = state.hand.copy()
        _clear_hand(state)
        state.last_hand_exhaust_count = len(keys)
        for key in keys:
            _exhaust_card(state, key)
    elif effect.type == EffectType.EXHAUST_NON_ATTACK_HAND and effect.target == Target.SELF:
        keys = [key for key in state.hand if not state.cards[key].is_attack]
        kept = [(index, key) for index, key in enumerate(state.hand)
                if state.cards[key].is_attack]
        state.retained_hand_indices = {
            new_index for new_index, (old_index, _) in enumerate(kept)
            if old_index in state.retained_hand_indices
        }
        state.free_hand_indices = {
            new_index for new_index, (old_index, _) in enumerate(kept)
            if old_index in state.free_hand_indices
        }
        state.forced_retain_hand_indices = {
            new_index for new_index, (old_index, _) in enumerate(kept)
            if old_index in state.forced_retain_hand_indices
        }
        state.hand = [key for _, key in kept]
        state.last_hand_exhaust_count = len(keys)
        for key in keys:
            _exhaust_card(state, key)
    elif effect.type == EffectType.EXHAUST_DRAW_PILE and effect.target == Target.SELF:
        for _ in range(len(state.draw_pile)):
            _exhaust_card(state, state.draw_pile.pop())
    elif effect.type == EffectType.LOSE_HP and effect.target == Target.SELF:
        _lose_player_hp(state, effect.amount)
    elif effect.type == EffectType.ADD_TO_DISCARD and effect.target in (Target.SELF, Target.PLAYER):
        assert effect.card is not None
        state.cards[effect.card.key] = effect.card
        state.discard_pile.extend([effect.card.key] * effect.amount)
    elif effect.type == EffectType.ADD_TO_DRAW_TOP and effect.target in (Target.SELF, Target.PLAYER):
        assert effect.card is not None
        state.cards[effect.card.key] = effect.card
        state.draw_pile.extend([effect.card.key] * effect.amount)
    elif effect.type == EffectType.ADD_TO_DRAW_RANDOM and effect.target in (Target.SELF, Target.PLAYER):
        assert effect.card is not None
        state.cards[effect.card.key] = effect.card
        for _ in range(effect.amount):
            index = int(state.rng.random() * (len(state.draw_pile) + 1))
            state.draw_pile.insert(index, effect.card.key)
    elif effect.type == EffectType.MOVE_CHOSEN_DISCARD_TO_DRAW_TOP and effect.target == Target.SELF:
        if chosen_discard_index is not None:
            state.draw_pile.append(state.discard_pile.pop(chosen_discard_index))
    elif effect.type == EffectType.MOVE_CHOSEN_DISCARD_TO_HAND and effect.target == Target.SELF:
        if chosen_discard_index is not None:
            if effect.make_moved_card_free:
                state.free_hand_indices.add(len(state.hand))
            state.hand.append(state.discard_pile.pop(chosen_discard_index))
    elif (effect.type == EffectType.MOVE_CHOSEN_DISCARD_TO_HAND_RETAIN
          and effect.target == Target.SELF):
        if chosen_discard_indices is None:
            raise ValueError("retained discard-to-hand transfer requires chosen cards")
        if (len(chosen_discard_indices) > effect.amount
                or tuple(sorted(set(chosen_discard_indices))) != chosen_discard_indices
                or any(index < 0 or index >= len(state.discard_pile)
                       for index in chosen_discard_indices)):
            raise ValueError("invalid retained discard-to-hand choice")
        selected = tuple(state.discard_pile[index] for index in chosen_discard_indices)
        for index in reversed(chosen_discard_indices):
            state.discard_pile.pop(index)
        for key in selected:
            state.forced_retain_hand_indices.add(len(state.hand))
            state.hand.append(key)
    elif effect.type == EffectType.RETURN_CHOSEN_EXHAUST_TO_HAND and effect.target == Target.SELF:
        eligible = [index for index, key in enumerate(state.exhaust_pile)
                    if state.cards[key].recoverable_from_exhaust]
        if len(eligible) == 1:
            state.hand.append(state.exhaust_pile.pop(eligible[0]))
        elif eligible:
            state.pending_exhaust_choice = True
    elif effect.type == EffectType.EXHAUST_SELF_FROM_DISCARD and effect.target == Target.SELF:
        if card is None:
            raise ValueError("self exhaust requires a source card")
        for index in range(len(state.discard_pile) - 1, -1, -1):
            if state.discard_pile[index] == card.key:
                state.discard_pile.pop(index)
                _exhaust_card(state, card.key)
                break
    elif effect.type == EffectType.MOVE_MATCHING_COST_DISCARD_TO_HAND and effect.target == Target.SELF:
        moved = [key for key in state.discard_pile
                 if _effective_card_cost(state, state.cards[key]) == effect.amount]
        state.discard_pile = [key for key in state.discard_pile
                              if _effective_card_cost(state, state.cards[key]) != effect.amount]
        state.hand.extend(moved)
    elif effect.type == EffectType.MOVE_TOP_DISCARD_IF_COST_TO_HAND and effect.target == Target.SELF:
        if (state.discard_pile and
                state.cards[state.discard_pile[-1]].cost == effect.amount):
            state.hand.append(state.discard_pile.pop())
    elif effect.type == EffectType.APPLY_WEAK and effect.target in (Target.ENEMY, Target.ALL_ENEMIES):
        if _enemy_prevents_weak(state):
            return
        before = state.enemy_weak
        state.enemy_weak = min(3, state.enemy_weak + effect.amount)
        _sync_status_power(state, player=False, status_effect=EffectType.APPLY_WEAK,
                           amount=state.enemy_weak)
        if state.enemy_weak > before:
            _trigger(state, Trigger.ENEMY_DEBUFF_TOKENS_APPLIED,
                     trigger_amount=state.enemy_weak - before)
    elif effect.type == EffectType.APPLY_WEAK and effect.target == Target.PLAYER:
        state.player_weak = min(3, state.player_weak + effect.amount)
        _sync_status_power(state, player=True, status_effect=EffectType.APPLY_WEAK,
                           amount=state.player_weak)
    elif effect.type == EffectType.APPLY_VULNERABLE and effect.target in (Target.ENEMY, Target.ALL_ENEMIES):
        before = state.enemy_vulnerable
        state.enemy_vulnerable = min(3, state.enemy_vulnerable + effect.amount)
        _sync_status_power(state, player=False,
                           status_effect=EffectType.APPLY_VULNERABLE,
                           amount=state.enemy_vulnerable)
        if state.enemy_vulnerable > before:
            _trigger(state, Trigger.ENEMY_DEBUFF_TOKENS_APPLIED,
                     trigger_amount=state.enemy_vulnerable - before)
    elif effect.type == EffectType.APPLY_VULNERABLE and effect.target == Target.PLAYER:
        state.player_vulnerable = min(3, state.player_vulnerable + effect.amount)
        _sync_status_power(state, player=True,
                           status_effect=EffectType.APPLY_VULNERABLE,
                           amount=state.player_vulnerable)
    elif (effect.type == EffectType.APPLY_POISON
          and effect.target in (Target.ENEMY, Target.ALL_ENEMIES, Target.ENEMY_ROW)):
        before = state.enemy_poison
        state.enemy_poison = min(_poison_pool_limit_for_active_enemy(state),
                                 state.enemy_poison + effect.amount)
        _sync_enemy_poison_power(state)
        _ensure_poison_proccer(state)
        if state.enemy_poison > before:
            _trigger(state, Trigger.ENEMY_DEBUFF_TOKENS_APPLIED,
                     trigger_amount=state.enemy_poison - before)
    elif effect.type == EffectType.MULTIPLY_POISON and effect.target in (Target.ENEMY, Target.ALL_ENEMIES):
        before = state.enemy_poison
        state.enemy_poison = min(_poison_pool_limit_for_active_enemy(state),
                                 state.enemy_poison * effect.amount)
        _sync_enemy_poison_power(state)
        _ensure_poison_proccer(state)
        if state.enemy_poison > before:
            _trigger(state, Trigger.ENEMY_DEBUFF_TOKENS_APPLIED,
                     trigger_amount=state.enemy_poison - before)
    elif (effect.type == EffectType.PROC_POISON
          and effect.target in (Target.ENEMY, Target.ALL_ENEMIES)):
        hp_before_poison = state.enemy_hp
        if not any(power.negate_incoming_hp_loss
                   and state.enemy_power_stacks.get(key, 0) > 0
                   for key, power in state.enemy_power_definitions.items()):
            state.enemy_hp = max(0, state.enemy_hp - state.enemy_poison)
        if hp_before_poison > state.enemy_hp:
            _react_to_first_enemy_hp_loss(state)
            _trigger(state, Trigger.ENEMY_HP_LOST,
                     trigger_amount=hp_before_poison - state.enemy_hp)
        _recover_enemy_from_first_defeat(state)
    elif effect.type == EffectType.GAIN_NOXIOUS_FUMES and effect.target == Target.ENEMY:
        state.noxious_fumes_single += effect.amount
    elif effect.type == EffectType.GAIN_NOXIOUS_FUMES and effect.target == Target.ALL_ENEMIES:
        state.noxious_fumes_area += effect.amount
    elif effect.type == EffectType.CLEAR_WEAK and effect.target == Target.PLAYER:
        state.player_weak = 0
        _sync_status_power(state, player=True, status_effect=EffectType.APPLY_WEAK,
                           amount=0)
    elif effect.type == EffectType.CLEAR_WEAK and effect.target == Target.ENEMY:
        state.enemy_weak = 0
        _sync_status_power(state, player=False, status_effect=EffectType.APPLY_WEAK,
                           amount=0)
    elif effect.type == EffectType.CLEAR_VULNERABLE and effect.target == Target.PLAYER:
        state.player_vulnerable = 0
        _sync_status_power(state, player=True,
                           status_effect=EffectType.APPLY_VULNERABLE,
                           amount=0)
    elif effect.type == EffectType.REDUCE_VULNERABLE and effect.target == Target.PLAYER:
        state.player_vulnerable = max(0, state.player_vulnerable - effect.amount)
        _sync_status_power(state, player=True,
                           status_effect=EffectType.APPLY_VULNERABLE,
                           amount=state.player_vulnerable)
    elif effect.type == EffectType.CLEAR_VULNERABLE and effect.target == Target.ENEMY:
        state.enemy_vulnerable = 0
        _sync_status_power(state, player=False,
                           status_effect=EffectType.APPLY_VULNERABLE,
                           amount=0)
    elif (effect.type == EffectType.GAIN_STRENGTH
          and effect.target in (Target.SELF, Target.ANY_PLAYER)):
        state.player_strength = (state.player_strength + effect.amount
                                 if effect.ignore_strength_cap else
                                 min(8, max(0, state.player_strength + effect.amount)))
    elif effect.type == EffectType.GAIN_DEXTERITY and effect.target == Target.SELF:
        state.player_dexterity = min(999, state.player_dexterity + effect.amount)
        _sync_dexterity_power(state)
    elif effect.type == EffectType.LOSE_DEXTERITY and effect.target == Target.SELF:
        state.player_dexterity = max(-999, state.player_dexterity - effect.amount)
        _sync_dexterity_power(state)
    elif effect.type == EffectType.GAIN_CARD_DAMAGE_BONUS and effect.target == Target.SELF:
        assert effect.required_card_tag is not None
        state.card_damage_bonuses[effect.required_card_tag] = (
            state.card_damage_bonuses.get(effect.required_card_tag, 0) + effect.amount
        )
    elif effect.type == EffectType.GAIN_CARD_BLOCK_BONUS and effect.target == Target.SELF:
        assert effect.required_card_tag is not None
        state.card_block_bonuses[effect.required_card_tag] = (
            state.card_block_bonuses.get(effect.required_card_tag, 0) + effect.amount
        )
    elif (effect.type == EffectType.GAIN_ZERO_COST_ATTACK_DAMAGE_BONUS
          and effect.target == Target.SELF):
        state.zero_cost_attack_damage_bonus += effect.amount
    elif (effect.type in (EffectType.GRANT_NEXT_CARD_FREE,
                          EffectType.GRANT_NEXT_ATTACK_FREE)
          and effect.target == Target.SELF):
        pass  # The active power stack is the pending cost waiver.
    elif effect.type == EffectType.MAKE_CURRENT_HAND_FREE and effect.target == Target.SELF:
        state.free_hand_indices.update(range(len(state.hand)))
    elif (effect.type == EffectType.GAIN_STRENGTH
          and effect.target in (Target.ENEMY, Target.ALL_ENEMIES)):
        amount = (effect.amount + effect.bonus_per_resource_unit
                  * _resource_amount(state, effect.scaling_resource)
                  if effect.scaling_resource is not None else effect.amount)
        state.enemy_strength = (state.enemy_strength + amount
                                if effect.ignore_strength_cap else
                                min(8, max(0, state.enemy_strength + amount)))
    elif effect.type == EffectType.GAIN_TEMP_STRENGTH and effect.target == Target.SELF:
        gained = min(effect.amount, max(0, 8 - state.player_strength))
        state.player_strength += gained
        state.temporary_strength += gained
    elif effect.type == EffectType.GAIN_NEXT_ATTACK_STRENGTH and effect.target == Target.SELF:
        gained = min(effect.amount, max(0, 8 - state.player_strength))
        state.player_strength += gained
        state.next_attack_strength += gained
    elif effect.type == EffectType.DOUBLE_STRENGTH and effect.target == Target.SELF:
        base_strength = state.player_strength - state.next_attack_strength
        state.player_strength = min(8, max(0, base_strength * 2
                                           + state.next_attack_strength))
    elif effect.type == EffectType.DOUBLE_BLOCK and effect.target == Target.SELF:
        state.block *= 2
    elif effect.type == EffectType.GAIN_METALLICIZE and effect.target == Target.SELF:
        state.player_metallicize += effect.amount
    elif effect.type == EffectType.GAIN_BARRICADE and effect.target == Target.SELF:
        state.player_barricade = True
    elif effect.type == EffectType.GAIN_BLOCK_RETENTION and effect.target == Target.SELF:
        state.block_retention_turns += effect.amount
    elif effect.type == EffectType.GAIN_BARRICADE and effect.target == Target.ENEMY:
        state.enemy_barricade = True
    elif effect.type == EffectType.GAIN_DEMON_FORM and effect.target == Target.SELF:
        state.player_demon_form += effect.amount
    elif effect.type == EffectType.INCREASE_HAND_SIZE and effect.target == Target.SELF:
        state.hand_size += effect.amount
    elif effect.type == EffectType.OFFER_COURIER_PURCHASE and effect.target == Target.SELF:
        if state.pending_courier_deck_choice or state.pending_purchase_offer is not None:
            raise ValueError("Courier purchase choice is already pending")
        if (not state.die_roll_locked
                and any(relic.key == "BoardGame:BGTheDieRelic" for relic in state.relics)):
            _lock_die_roll(state)
        state.pending_courier_deck_choice = True
    elif effect.type == EffectType.PLAY_COPY_LAST_CARD_AT_X_COST and effect.target == Target.SELF:
        if x_energy is None:
            raise ValueError("played-card copy requires chosen X Energy")
        source = _last_copyable_card_at_cost(state, x_energy)
        if source is not None:
            key = f"{source.key}#doppelganger-copy"
            while key in state.cards:
                key += "#"
            copied = replace(source, key=key, copyable=False,
                             copyable_by_history=False)
            state.cards[key] = copied
            state.purged_queued_cards.add(key)
            copied_action = PlayCard(0, orb_index, None,
                                     chosen_hand_indices or (),
                                     chosen_discard_index,
                                     chosen_discard_indices or (),
                                     enemy_index=state.active_enemy_index,
                                     other_enemy_index=chosen_other_enemy_index)
            _resolve_played_card(state, copied, copied_action, cost=source.cost)
    elif effect.type == EffectType.SUMMON_ENEMY and effect.target == Target.SELF:
        if state.enemy_definition is None:
            raise ValueError("summon needs a living enemy source and definition")
        if not state.enemy_members:
            state.enemy_members = [state.enemy_snapshot()]
        summoner_index = state.active_enemy_index
        if effect.summon_slot_group is not None:
            group = effect.summon_slot_group
            remaining = list(effect.enemy_options)
            for slot in range(effect.amount):
                choice_key = (summoner_index, group, slot)
                if choice_key not in state.summon_slot_choices:
                    pick = int(state.rng.random() * len(remaining))
                    state.summon_slot_choices[choice_key] = remaining.pop(pick)
                if any(
                    (state.enemy_summoner_index if index == state.active_enemy_index
                     else state.enemy_members[index].summoner_index) == summoner_index
                    and (state.enemy_summon_slot_group if index == state.active_enemy_index
                         else state.enemy_members[index].summon_slot_group) == group
                    and (state.enemy_summon_slot if index == state.active_enemy_index
                         else state.enemy_members[index].summon_slot) == slot
                    for index in state.living_enemy_indices()
                ):
                    continue
                summoned = state.summon_slot_choices[choice_key]
                index = len(state.enemy_members)
                state.enemy_members.append(EnemyMember(
                    summoned.hp, summoned.hp, summoned.attack, summoned,
                    summoner_index=summoner_index, summon_slot_group=group,
                    summon_slot=slot))
                with _target_enemy(state, index):
                    for opening in summoned.prebattle_effects:
                        _resolve(state, opening)
                    for nested in effect.on_summon_effects:
                        _resolve(state, nested)
            return None
        summon_keys = ({effect.enemy.key} if effect.enemy is not None else
                       {option.key for option in effect.enemy_options})
        for _ in range(effect.amount):
            living_summons = sum(
                (state.enemy_summoner_index if index == state.active_enemy_index
                 else state.enemy_members[index].summoner_index) == summoner_index
                and (definition := (state.enemy_definition if index == state.active_enemy_index
                                    else state.enemy_members[index].definition)) is not None
                and definition.key in summon_keys
                for index in state.living_enemy_indices())
            if (effect.max_living_summons is not None
                    and living_summons >= effect.max_living_summons):
                break
            if effect.enemy is not None:
                summoned = effect.enemy
            elif effect.summon_pool is not None:
                pool = state.summon_pools.get(effect.summon_pool)
                if not pool:
                    pool = list(effect.enemy_options)
                    state.rng.shuffle(pool)
                    state.summon_pools[effect.summon_pool] = pool
                summoned = pool.pop(0)
            else:
                summoned = effect.enemy_options[int(state.rng.random()
                                                    * len(effect.enemy_options))]
            index = len(state.enemy_members)
            state.enemy_members.append(EnemyMember(
                summoned.hp, summoned.hp, summoned.attack, summoned,
                summoner_index=summoner_index))
            with _target_enemy(state, index):
                for opening in summoned.prebattle_effects:
                    _resolve(state, opening)
                for nested in effect.on_summon_effects:
                    _resolve(state, nested)
    else:
        raise ValueError(f"unsupported effect and target: {effect}")


def _matches_drawn_card(triggered: TriggeredEffect,
                        drawn_card: CardDefinition | None) -> bool:
    if not triggered.drawn_card_kinds and not triggered.drawn_card_tags:
        return True
    return (drawn_card is not None
            and (drawn_card.kind in triggered.drawn_card_kinds
                 or any(tag in drawn_card.tags for tag in triggered.drawn_card_tags)))


def _trigger(state: GameState, trigger: Trigger, *,
             drawn_card: CardDefinition | None = None,
             trigger_amount: int = 1,
             from_attack: bool = False,
             power_stacks_at_trigger: dict[str, int] | None = None,
             relic_count_at_trigger: int | None = None) -> None:
    stop_on_combat_end = trigger in (Trigger.END_TURN_BEFORE_CARDS,
                                     Trigger.END_TURN)
    relics = (state.relics if relic_count_at_trigger is None else
              state.relics[:relic_count_at_trigger])
    for relic_index, relic in enumerate(relics):
        for trigger_index, triggered in enumerate(relic.triggered_effects):
            usage_key = ("relic", relic_index, trigger_index)
            if (triggered.trigger == trigger
                    and (not triggered.requires_attack or from_attack)
                    and (not triggered.requires_die_rolls
                         or state.enemy_roll in triggered.requires_die_rolls)
                    and (not triggered.requires_other_living_enemy
                         or bool(state.living_enemy_indices()))
                    and (triggered.requires_stance is None or
                         state.stance == triggered.requires_stance)
                    and (triggered.requires_character is None or
                         state.character == triggered.requires_character)
                    and (triggered.max_triggers_per_turn is None or
                         state.trigger_uses_this_turn.get(usage_key, 0)
                         < triggered.max_triggers_per_turn)
                    and (triggered.max_triggers_per_combat is None or
                         state.trigger_uses_this_combat.get(usage_key, 0)
                         < triggered.max_triggers_per_combat)
                    and _matches_drawn_card(triggered, drawn_card)
                    and (not triggered.requires_living_enemy or state.enemy_hp > 0)
                    and (triggered.max_player_block_exclusive is None or
                         state.block < triggered.max_player_block_exclusive)
                    and (triggered.max_player_hp_exclusive is None or
                         state.player_hp < triggered.max_player_hp_exclusive)
                    and (triggered.probability == 1.0 or
                         (triggered.probability > 0.0 and
                         state.rng.random() < triggered.probability))):
                if triggered.max_triggers_per_turn is not None:
                    state.trigger_uses_this_turn[usage_key] = (
                        state.trigger_uses_this_turn.get(usage_key, 0) + 1)
                if triggered.max_triggers_per_combat is not None:
                    state.trigger_uses_this_combat[usage_key] = (
                        state.trigger_uses_this_combat.get(usage_key, 0) + 1)
                for effect in triggered.effects:
                    resolved = (replace(effect, amount=effect.amount * trigger_amount)
                                if triggered.scale_with_trigger_amount else effect)
                    if triggered.defer_to_action_end:
                        state.deferred_effects.append((resolved, triggered.requires_living_enemy,
                                                       triggered.requires_combat_continuing,
                                                       None, state.active_enemy_index))
                    else:
                        _resolve(state, resolved)
                    if stop_on_combat_end and state.terminal:
                        return

    for key, power in tuple(state.player_power_definitions.items()):
        stacks = (state.power_stacks.get(key, 0)
                  if power_stacks_at_trigger is None else
                  power_stacks_at_trigger.get(key, 0))
        if not stacks:
            continue
        for trigger_index, triggered in enumerate(power.triggered_effects):
            usage_key = ("player_power", key, trigger_index)
            if (triggered.trigger == trigger
                    and (not triggered.requires_attack or from_attack)
                    and (not triggered.requires_die_rolls
                         or state.enemy_roll in triggered.requires_die_rolls)
                    and (not triggered.requires_other_living_enemy
                         or bool(state.living_enemy_indices()))
                    and (triggered.requires_stance is None or
                         state.stance == triggered.requires_stance)
                    and (triggered.max_triggers_per_turn is None or
                         state.trigger_uses_this_turn.get(usage_key, 0)
                         < triggered.max_triggers_per_turn)
                    and (triggered.max_triggers_per_combat is None or
                         state.trigger_uses_this_combat.get(usage_key, 0)
                         < triggered.max_triggers_per_combat)
                    and _matches_drawn_card(triggered, drawn_card)
                    and (not triggered.requires_living_enemy or state.enemy_hp > 0)
                    and (triggered.max_player_block_exclusive is None or
                         state.block < triggered.max_player_block_exclusive)
                    and (triggered.max_player_hp_exclusive is None or
                         state.player_hp < triggered.max_player_hp_exclusive)
                    and (triggered.probability == 1.0 or
                         (triggered.probability > 0.0 and
                         state.rng.random() < triggered.probability))):
                if triggered.max_triggers_per_turn is not None:
                    state.trigger_uses_this_turn[usage_key] = (
                        state.trigger_uses_this_turn.get(usage_key, 0) + 1)
                if triggered.max_triggers_per_combat is not None:
                    state.trigger_uses_this_combat[usage_key] = (
                        state.trigger_uses_this_combat.get(usage_key, 0) + 1)
                for effect in triggered.effects:
                    amount = effect.amount
                    if triggered.scale_with_power_stacks:
                        amount *= stacks
                    if triggered.scale_with_trigger_amount:
                        amount *= trigger_amount
                    resolved = replace(effect, amount=amount)
                    if triggered.defer_to_action_end:
                        state.deferred_effects.append((resolved, triggered.requires_living_enemy,
                                                       triggered.requires_combat_continuing,
                                                       None, state.active_enemy_index))
                    else:
                        _resolve(state, resolved)
                    if stop_on_combat_end and state.terminal:
                        return
        if trigger == Trigger.END_TURN and power.expires_after_end_turn:
            state.power_stacks.pop(key, None)
            state.player_power_definitions.pop(key, None)
            state.active_powers = [source for source in state.active_powers
                                   if not any(effect.type == EffectType.APPLY_POWER
                                              and effect.power is not None
                                              and effect.power.key == key
                                              for effect in state.cards[source].effects)]

    if (trigger in (Trigger.TURN_START_AFTER_DRAW, Trigger.END_TURN_BEFORE_CARDS)
            and state.timed_power_instances):
        active_instances = tuple(state.timed_power_instances)
        state.timed_power_instances.clear()
        expired_keys = set()
        for power, remaining, source_key in active_instances:
            if power.triggered_effects[0].trigger != trigger:
                state.timed_power_instances.append((power, remaining, source_key))
                continue
            for triggered in power.triggered_effects:
                if (not (remaining == 1 and power.skip_final_timed_trigger)
                        and (remaining == 1 or not power.timed_trigger_on_expiry_only)
                        and triggered.trigger == trigger
                        and (triggered.requires_stance is None
                             or state.stance == triggered.requires_stance)
                        and (not triggered.requires_living_enemy or state.enemy_hp > 0)
                        and (triggered.max_player_hp_exclusive is None
                             or state.player_hp < triggered.max_player_hp_exclusive)
                        and (triggered.probability == 1.0 or
                             (triggered.probability > 0.0
                              and state.rng.random() < triggered.probability))):
                    for effect in triggered.effects:
                        _resolve(state, effect)
            if remaining > 1:
                state.timed_power_instances.append((power, remaining - 1, source_key))
            else:
                if power.exhaust_source_on_expiry and source_key is not None:
                    if source_key in state.active_powers:
                        state.active_powers.remove(source_key)
                    _exhaust_card(state, source_key)
                expired_keys.add(power.key)
                if power.remove_power_play_count_on_expiry:
                    state.powers_played_this_combat = max(0, state.powers_played_this_combat - 1)
            if stop_on_combat_end and state.terminal:
                break
        for key in expired_keys:
            if (not any(power.key == key for power, _, _ in state.timed_power_instances)
                    and not state.power_stacks.get(key, 0)):
                state.player_power_definitions.pop(key, None)

    if trigger == Trigger.END_TURN:
        for key, pending in tuple(state.pending_power_stacks.items()):
            power = state.player_power_definitions[key]
            state.power_stacks[key] = state.power_stacks.get(key, 0) + pending
            for stack_effect in power.stack_effects:
                _resolve(state, replace(stack_effect, amount=stack_effect.amount * pending))
            state.pending_power_stacks.pop(key)

    if state.enemy_hp <= 0 and trigger not in (Trigger.PLAYER_NORMAL_ATTACK,
                                               Trigger.ENEMY_HP_LOST,
                                               Trigger.ENEMY_DAMAGE_HP_LOST,
                                               Trigger.ENEMY_ATTACK_HP_LOST,
                                               Trigger.ENEMY_DEFEATED,
                                               Trigger.ENEMY_NORMAL_DAMAGE_RECEIVED,
                                               Trigger.ENEMY_BLOCK_BROKEN):
        return
    for key, power in tuple(state.enemy_power_definitions.items()):
        stacks = state.enemy_power_stacks.get(key, 0)
        if not stacks:
            continue
        for trigger_index, triggered in enumerate(power.triggered_effects):
            usage_key = ("enemy_power", key, trigger_index)
            if (triggered.trigger == trigger
                    and (not triggered.requires_attack or from_attack)
                    and (not triggered.requires_other_living_enemy
                         or bool(state.living_enemy_indices()))
                    and (triggered.requires_stance is None or
                         state.stance == triggered.requires_stance)
                    and (triggered.max_triggers_per_turn is None or
                         state.trigger_uses_this_turn.get(usage_key, 0)
                         < triggered.max_triggers_per_turn)
                    and (triggered.max_triggers_per_combat is None or
                         state.trigger_uses_this_combat.get(usage_key, 0)
                         < triggered.max_triggers_per_combat)
                    and _matches_drawn_card(triggered, drawn_card)
                    and (triggered.probability == 1.0 or
                         (triggered.probability > 0.0 and
                         state.rng.random() < triggered.probability))):
                if triggered.max_triggers_per_turn is not None:
                    state.trigger_uses_this_turn[usage_key] = (
                        state.trigger_uses_this_turn.get(usage_key, 0) + 1)
                if triggered.max_triggers_per_combat is not None:
                    state.trigger_uses_this_combat[usage_key] = (
                        state.trigger_uses_this_combat.get(usage_key, 0) + 1)
                for effect in triggered.effects:
                    amount = effect.amount
                    if triggered.scale_with_power_stacks:
                        amount *= stacks
                    if triggered.scale_with_trigger_amount:
                        amount *= trigger_amount
                    resolved = replace(effect, amount=amount)
                    if triggered.defer_to_action_end:
                        source = None
                        if triggered.replace_deferred_from_same_source:
                            source = (f"enemy_power:{state.active_enemy_index}:{key}:"
                                      f"{trigger_index}:{state.current_card_play_id}"
                                      if trigger == Trigger.ATTACK_EFFECT_TARGETED_ENEMY
                                      else f"enemy_power:{state.active_enemy_index}:"
                                           f"{key}:{trigger_index}")
                        pending = (resolved, triggered.requires_living_enemy,
                                   triggered.requires_combat_continuing,
                                   source, state.active_enemy_index)
                        previous = next((index for index, (_, _, _, queued_source, _)
                                         in enumerate(state.deferred_effects)
                                         if source is not None and queued_source == source), None)
                        if previous is None:
                            state.deferred_effects.append(pending)
                        else:
                            state.deferred_effects[previous] = pending
                    else:
                        _resolve(state, resolved)
        if trigger == Trigger.ENEMY_TURN_END and power.defeat_enemy_when_stacks_expire:
            if stacks == 1:
                state.enemy_power_stacks.pop(key, None)
                state.enemy_power_definitions.pop(key, None)
                state.enemy_hp = 0
                _recover_enemy_from_first_defeat(state)
                break
            state.enemy_power_stacks[key] = stacks - 1
        if (trigger == Trigger.ENEMY_TURN_END
                and power.decrement_stacks_on_enemy_turn_end
                and stacks > 1):
            state.enemy_power_stacks[key] = stacks - 1
    if trigger == Trigger.ENEMY_TURN_END:
        for key, remaining in tuple(state.enemy_power_turn_ends_remaining.items()):
            if key not in state.enemy_power_stacks:
                state.enemy_power_turn_ends_remaining.pop(key, None)
            elif remaining == 1:
                state.enemy_power_turn_ends_remaining.pop(key, None)
                state.enemy_power_stacks.pop(key, None)
                state.enemy_power_definitions.pop(key, None)
            else:
                state.enemy_power_turn_ends_remaining[key] = remaining - 1


def _flush_deferred_effects(state: GameState) -> None:
    while state.deferred_effects and not state.pending_enemy_target_effects:
        effect, requires_living_enemy, requires_combat_continuing, _, enemy_index = (
            state.deferred_effects.pop(0))
        living = state.living_enemy_indices()
        if ((not requires_living_enemy or enemy_index in living)
                and (not requires_combat_continuing or bool(living))):
            with _target_enemy(state, enemy_index):
                _resolve(state, effect)


def _exhaust_card(state: GameState, key: str) -> None:
    card = state.cards[key]
    if not card.purge_on_exhaust:
        state.exhaust_pile.append(key)
    for effect in card.on_exhaust_effects:
        _resolve(state, effect, card=card, card_effect=True)
    _trigger(state, Trigger.CARD_EXHAUST)


def _shuffle_draw_pile(state: GameState) -> None:
    state.rng.shuffle(state.draw_pile)
    _trigger(state, Trigger.DRAW_PILE_SHUFFLED)


def _draw(state: GameState, count: int) -> tuple[str, ...]:
    if state.no_draw:
        return ()
    drawn = []
    for index in range(count):
        if not state.draw_pile:
            if not state.discard_pile:
                break
            state.draw_pile = state.discard_pile
            state.discard_pile = []
            _shuffle_draw_pile(state)
            if state.terminal:
                break
            if state.pending_enemy_target_effects:
                state.pending_draw_count += count - index
                break
        key = state.draw_pile.pop()
        drawn.append(key)
        state.hand.append(key)
        card = state.cards[key]
        for effect in card.on_draw_effects:
            _resolve(state, effect, card=card)
        _trigger(state, Trigger.CARD_DRAW, drawn_card=card)
        if state.pending_enemy_target_effects and index + 1 < count:
            state.pending_draw_count += count - index - 1
            break
    return tuple(drawn)


def _resolve_effect_sequence(state: GameState,
                             continuation: EffectSequenceContinuation) -> None:
    state.pending_effect_sequence_continuation = None
    with _target_enemy(state, continuation.enemy_index):
        for index, effect in enumerate(continuation.remaining_effects):
            _resolve(state, effect,
                     chosen_hand_indices=continuation.chosen_hand_indices,
                     chosen_discard_index=continuation.chosen_discard_index,
                     chosen_discard_indices=continuation.chosen_discard_indices,
                     potion_draw_pending=continuation.potion_draw_pending)
            if state.pending_draw_count or state.pending_enemy_target_effects:
                state.pending_effect_sequence_continuation = replace(
                    continuation,
                    remaining_effects=continuation.remaining_effects[index + 1:])
                return


def _finish_draw_result(state: GameState,
                        continuation: DrawResultContinuation) -> None:
    if continuation.kind == "queued_play":
        if continuation.drawn:
            state.pending_autoplay_cards = continuation.drawn
            state.pending_autoplay_exhaust = continuation.exhaust_queued_played
        elif state.autoplay_pool_stack:
            (state.pending_autoplay_cards, state.pending_autoplay_exhaust,
             _) = state.autoplay_pool_stack[-1]
            state.autoplay_pool_stack = state.autoplay_pool_stack[:-1]
    elif continuation.kind == "skill_block":
        if continuation.drawn and state.cards[continuation.drawn[0]].is_skill:
            _gain_player_block(state, max(0, continuation.amount
                                          + state.player_dexterity))
    else:
        raise ValueError("unknown draw result continuation")


def _current_enemy_move(state: GameState):
    if state.enemy_override_move is not None:
        return state.enemy_override_move
    enemy = state.enemy_definition
    if enemy is None or state.enemy_move_index is None:
        return None
    move_set = (enemy.scripted_moves
                if enemy.scripted_moves and (not enemy.moves or
                    state.enemy_turns_taken < len(enemy.scripted_moves) or
                    state.enemy_forced_move_index is not None)
                else enemy.moves)
    return move_set[state.enemy_move_index]


def _refresh_enemy_attack_intents(state: GameState) -> None:
    for index in state.combat_enemy_indices():
        with _target_enemy(state, index):
            move = _current_enemy_move(state)
            if move is not None:
                state.enemy_attack = sum(
                    _enemy_attack_hit_value(state, effect)
                    for effect in move.effects
                    if _is_enemy_player_attack(effect))


def _apply_enemy_intent_effects(state: GameState) -> None:
    move = _current_enemy_move(state)
    if isinstance(move, EnemyMove) and state.die_roll_locked and state.enemy_hp > 0:
        for effect in move.intent_effects:
            _resolve(state, effect)


def _enemy_intended_hit_count(state: GameState) -> int:
    move = _current_enemy_move(state)
    if move is None:
        return int(state.enemy_attack > 0)
    return sum(_is_enemy_player_attack(effect) for effect in move.effects)


def _attacking_enemy_count(state: GameState) -> int:
    count = 0
    for index in state.combat_enemy_indices():
        with _target_enemy(state, index):
            count += int(_enemy_intended_hit_count(state) > 0)
    return count


def _set_enemy_move_for_roll(state: GameState, roll: int) -> None:
    state.enemy_override_move = None
    state.enemy_roll = roll
    enemy = state.enemy_definition
    if (state.enemy_ally_defeat_move_active and enemy is not None
            and enemy.on_ally_defeat_move is not None):
        state.enemy_override_move = enemy.on_ally_defeat_move
        state.enemy_attack = sum(
            _enemy_attack_hit_value(state, effect)
            for effect in enemy.on_ally_defeat_move.effects
            if _is_enemy_player_attack(effect))
        return
    if enemy is None or not (enemy.moves or enemy.scripted_moves):
        return
    if enemy.scripted_moves and (not enemy.moves
                                 or state.enemy_turns_taken < len(enemy.scripted_moves)
                                 or state.enemy_forced_move_index is not None):
        if state.enemy_forced_move_index is not None:
            state.enemy_move_index = state.enemy_forced_move_index
        elif (enemy.scripted_loop_start is not None
                and state.enemy_turns_taken >= len(enemy.scripted_moves)):
            start = enemy.scripted_loop_start
            state.enemy_move_index = start + ((state.enemy_turns_taken - start)
                                              % (len(enemy.scripted_moves) - start))
        else:
            state.enemy_move_index = min(state.enemy_turns_taken,
                                         len(enemy.scripted_moves) - 1)
        move = enemy.scripted_moves[state.enemy_move_index]
    else:
        state.enemy_move_index = next(
            index for index, move in enumerate(enemy.moves) if roll in move.rolls
        )
        move = enemy.moves[state.enemy_move_index]
    state.enemy_attack = sum(
        _enemy_attack_hit_value(state, effect)
        for effect in move.effects
        if _is_enemy_player_attack(effect)
    )


def _choose_enemy_move(state: GameState) -> None:
    enemies = (tuple(member.definition for member in state.enemy_members)
               if state.enemy_members else (state.enemy_definition,))
    needs_die = any(triggered.trigger == Trigger.DIE_LOCK
                    for relic in state.relics for triggered in relic.triggered_effects) or any(
                        effect.type in _DIE_MODIFIERS
                        for relic in state.relics for effect in relic.active_effects) or any(
                            relic.active_die_rolls for relic in state.relics) or any(
                            effect.type == EffectType.SELECT_DIE_ROLL
                            for potion in state.potions for effect in potion.effects)
    roll = (int(state.rng.random() * 6) + 1
            if needs_die or any(enemy is not None and enemy.moves
                                for enemy in enemies) else 0)
    for index in state.living_enemy_indices():
        with _target_enemy(state, index):
            _set_enemy_move_for_roll(state, roll)


def _finish_start_turn_after_draw(state: GameState) -> None:
    if state.noxious_fumes_single:
        _resolve(state, Effect(EffectType.APPLY_POISON,
                               state.noxious_fumes_single, Target.ENEMY))
    if state.noxious_fumes_area:
        _resolve(state, Effect(EffectType.APPLY_POISON,
                               state.noxious_fumes_area, Target.ALL_ENEMIES))
    _choose_enemy_move(state)
    state.initial_die_roll = state.enemy_roll
    state.die_roll_locked = not any(
        state.relic_uses[index] < relic.active_uses_per_combat
        and any(effect.type in _DIE_MODIFIERS for effect in relic.active_effects)
        for index, relic in enumerate(state.relics)
    ) and not any(effect.type == EffectType.SELECT_DIE_ROLL
                  for potion in state.potions for effect in potion.effects)
    if state.die_roll_locked:
        _trigger(state, Trigger.DIE_LOCK)
        if state.pending_enemy_target_effects:
            state.pending_die_lock_after_enemy_choice = True
        else:
            _finish_die_lock(state)


def _finish_die_lock(state: GameState) -> None:
    for index in state.living_enemy_indices():
        with _target_enemy(state, index):
            _apply_enemy_intent_effects(state)
    _trigger(state, Trigger.TURN_START_AFTER_INTENT)


def _complete_start_turn(state: GameState) -> None:
    if state.turn == 1:
        _trigger(state, Trigger.FIRST_TURN_START)
    _draw(state, state.hand_size + state.extra_draw_per_turn)
    if state.pending_draw_count:
        state.pending_start_turn_draw = True
        return
    _trigger(state, Trigger.TURN_START_AFTER_DRAW)
    if state.pending_enemy_target_effects:
        state.pending_turn_start_after_enemy_choice = True
        return
    _finish_start_turn_after_draw(state)


def _start_turn(state: GameState) -> None:
    leftover_energy = (state.energy if state.turn > 0 and
                       any(relic.retain_unused_energy for relic in state.relics)
                       else 0)
    state.turn += 1
    state.player_hp_lost_this_turn = 0
    state.cards_played_this_turn = 0
    state.played_cards_this_turn = ()
    state.attacks_played_this_turn = 0
    state.cards_discarded_this_turn = 0
    state.power_cards_played_this_turn = 0
    state.stance_changed_this_turn = False
    state.power_uses_this_turn.clear()
    state.relic_uses_this_turn = [0] * len(state.relics)
    state.trigger_uses_this_turn.clear()
    state.energy = min(ENERGY_CAP, state.max_energy +
                       state.extra_energy_per_turn + leftover_energy)
    if not state.player_barricade and not state.block_retention_turns:
        state.block = 0
    state.block_retention_turns = max(0, state.block_retention_turns - 1)
    state.no_draw = False
    state.player_strength = min(8, max(0, state.player_strength
                                       + state.player_demon_form))
    _trigger(state, Trigger.TURN_START)
    if state.pending_scry_cards:
        state.pending_turn_start_after_scry = True
        return
    _complete_start_turn(state)


def new_game(
    seed: int = 0,
    deck: tuple[str, ...] = STARTER_COMBAT.deck,
    cards: dict[str, CardDefinition] | None = None,
    relics: tuple[RelicDefinition, ...] = (),
    player_hp: int = STARTER_COMBAT.player_hp,
    enemy_hp: int = STARTER_COMBAT.enemy_hp,
    enemy_attack: int = STARTER_COMBAT.enemy_attack,
    max_energy: int = STARTER_COMBAT.max_energy,
    hand_size: int = STARTER_COMBAT.hand_size,
    enemy: EnemyDefinition | None = None,
    player_max_hp: int | None = None,
    potions: tuple[PotionDefinition, ...] = (),
    orb_slots: int = 3,
    player_gold: int = 0,
    potion_capacity: int = 3,
    potion_deck: tuple[str, ...] | None = None,
    potion_catalog: dict[str, PotionDefinition] | None = None,
    relic_deck: tuple[str, ...] | None = None,
    relic_catalog: dict[str, RelicDefinition] | None = None,
    enemies: tuple[EnemyDefinition, ...] | None = None,
    enemy_rows: tuple[int, ...] | None = None,
    post_start_effects: tuple[Effect, ...] = (),
    initial_relic_uses: tuple[int, ...] | None = None,
    character: BoardGameClass | None = None,
    boss_enemy_index: int | None = None,
) -> GameState:
    from .potion_deck import shuffled_potion_deck
    from .relic_deck import shuffled_relic_deck
    from .content.board_game.potions import POTIONS
    from .content.board_game.relics import RELICS

    if character is not None and not isinstance(character, BoardGameClass):
        raise ValueError("invalid board-game character")

    if enemies is not None:
        if enemy is not None or not enemies or any(
                not isinstance(member, EnemyDefinition) for member in enemies):
            raise ValueError("enemies must be a nonempty tuple of enemy definitions")
        enemy = enemies[0]
    if enemy_rows is not None:
        if (len(enemy_rows) != (len(enemies) if enemies is not None else 1)
                or any(type(row) is not int or row < 0 for row in enemy_rows)):
            raise ValueError("enemy rows must match encounter members")
    if (boss_enemy_index is not None
            and (type(boss_enemy_index) is not int or boss_enemy_index < 0
                 or boss_enemy_index >= (len(enemies) if enemies is not None else 1)
                 or (enemies is None and enemy is None))):
        raise ValueError("Boss index must identify an encounter member")
    if enemy is not None:
        enemy_hp, enemy_attack = enemy.hp, enemy.attack
    if player_max_hp is None:
        player_max_hp = player_hp
    if initial_relic_uses is None:
        initial_relic_uses = (0,) * len(relics)
    if (len(initial_relic_uses) != len(relics)
            or any(type(uses) is not int or uses < 0
                   for uses in initial_relic_uses)):
        raise ValueError("initial relic uses must match owned relics")
    definitions = dict(CARDS if cards is None else cards)
    if any(key not in definitions for key in deck):
        raise ValueError("deck contains undefined card")
    if (min(player_hp, enemy_hp, max_energy, hand_size) <= 0
            or max_energy > ENERGY_CAP
            or enemy_attack < 0 or player_max_hp < player_hp or orb_slots < 0
            or player_gold < 0 or type(potion_capacity) is not int
            or potion_capacity <= 0 or len(potions) > potion_capacity):
        raise ValueError("invalid initial game values")
    if potion_deck is None:
        potion_deck = shuffled_potion_deck(seed)
    if not potion_deck or any(not isinstance(key, str) or not key for key in potion_deck):
        raise ValueError("potion deck must contain potion keys")
    if potion_catalog is None:
        potion_catalog = POTIONS
    if relic_deck is None:
        relic_deck = shuffled_relic_deck(seed)
    if not relic_deck or any(not isinstance(key, str) or not key for key in relic_deck):
        raise ValueError("relic deck must contain relic keys")
    if relic_catalog is None:
        relic_catalog = RELICS
    state = GameState(player_hp, player_max_hp, enemy_hp, enemy_hp, enemy_attack,
                      max_energy, max_energy, 0, 0, [], list(deck), [],
                      definitions, relics, enemy, RNG(seed), hand_size,
                      potions=list(potions), orb_slots=orb_slots,
                      relic_uses=list(initial_relic_uses),
                      relic_uses_this_turn=[0] * len(relics), player_gold=player_gold,
                      potion_capacity=potion_capacity, potion_deck=tuple(potion_deck),
                      potion_catalog=potion_catalog.copy(),
                      relic_deck=tuple(relic_deck), relic_catalog=relic_catalog.copy())
    state.character = character
    state.boss_enemy_index = boss_enemy_index
    if enemies is not None:
        state.enemy_members = [state.enemy_snapshot()] + [
            EnemyMember(member.hp, member.hp, member.attack, member)
            for member in enemies[1:]]
        if enemy_rows is not None:
            for member, row in zip(state.enemy_members, enemy_rows):
                member.row = row
            state.enemy_row = enemy_rows[0]
        for index, member in enumerate(enemies):
            with _target_enemy(state, index):
                for effect in member.prebattle_effects:
                    _resolve(state, effect)
    elif enemy is not None:
        for effect in enemy.prebattle_effects:
            _resolve(state, effect)
    if enemies is None and enemy_rows is not None:
        state.enemy_row = enemy_rows[0]
    for relic in relics:
        for effect in relic.passive_effects:
            if effect.type not in (EffectType.IGNORE_MAP_PATHS,
                                   EffectType.TELEPORT_TO_HIGHER_MAP_ROOM):
                _resolve(state, effect)
    _trigger(state, Trigger.PRE_BATTLE)
    state.rng.shuffle(state.draw_pile)
    _start_turn(state)
    _trigger(state, Trigger.COMBAT_START)
    _flush_deferred_effects(state)
    for effect in post_start_effects:
        _resolve(state, effect)
    return state


def _queued_card_playable(state: GameState, card: CardDefinition) -> bool:
    if not card.playable:
        return False
    if any((power.blocks_card_play and state.power_stacks.get(key, 0) > 0)
           or (power.card_play_budget and state.power_stacks.get(key, 0) <= 0)
           for key, power in state.player_power_definitions.items()):
        return False
    if (card.blocked_by_power is not None
            and state.power_stacks.get(card.blocked_by_power.key, 0)):
        return False
    if card.requires_empty_draw_pile and state.draw_pile:
        return False
    other_hand = state.hand.copy()
    if card.key in other_hand:
        other_hand.pop(len(other_hand) - 1 - other_hand[::-1].index(card.key))
    if card.attack_only_hand and any(not state.cards[key].is_attack for key in other_hand):
        return False
    if card.requires_no_other_attacks and any(state.cards[key].is_attack
                                               for key in other_hand):
        return False
    return True


def _potion_enemy_choices(state: GameState, potion: PotionDefinition) -> tuple[int, ...]:
    living = state.living_enemy_indices()
    if any(effect.target == Target.ENEMY for effect in potion.effects):
        return living
    if not any(effect.target == Target.ENEMY_ROW for effect in potion.effects):
        return (0,)
    return _living_row_representatives(state)


def _card_effects_need_enemy_choice(effects: tuple[Effect, ...]) -> bool:
    return any(effect.target == Target.ENEMY or
               (effect.type == EffectType.CHOOSE_CARD_OPTION and
                any(option_effect.target == Target.ENEMY
                    for option in effect.options
                    for option_effect in option.effects))
               for effect in effects)


def _other_enemy_choices(state: GameState, effects: tuple[Effect, ...],
                         enemy_index: int) -> tuple[int | None, ...]:
    if not any(effect.target == Target.OTHER_ENEMY for effect in effects):
        return (None,)
    return (None, *(index for index in state.living_enemy_indices()
                    if index != enemy_index))


def _living_row_representatives(state: GameState) -> tuple[int, ...]:
    rows: set[int] = set()
    representatives = []
    for index in state.living_enemy_indices():
        row = (state.enemy_row if index == state.active_enemy_index
               else state.enemy_members[index].row)
        if row not in rows:
            rows.add(row)
            representatives.append(index)
    return tuple(representatives)


def _active_relic_actions(state: GameState) -> tuple[UseRelic, ...]:
    actions = []
    for index, relic in enumerate(state.relics):
        if ((not relic.active_effects)
                or (relic.active_uses_per_combat and
                    state.relic_uses[index] >= relic.active_uses_per_combat)
                or (relic.active_uses_per_turn and
                    state.relic_uses_this_turn[index] >= relic.active_uses_per_turn)
                or (relic.active_die_rolls and
                    (not state.die_roll_locked or
                     state.enemy_roll not in relic.active_die_rolls or
                     not state.hand))
                or (relic.active_requires_player_hp_loss
                    and not state.player_lost_hp_this_combat)
                or (relic.active_requires_power_played_this_turn
                    and not state.power_cards_played_this_turn)
                or (relic.active_window_power is not None
                    and not state.power_stacks.get(relic.active_window_power.key, 0))
                or any(effect.type in _DIE_MODIFIERS
                       for effect in relic.active_effects)):
            continue
        actions.extend(UseRelic(index, indices, discard_index, discard_indices)
                       for indices in _hand_choices(relic.active_effects, len(state.hand))
                       for discard_index in _discard_choices(relic.active_effects,
                                                             len(state.discard_pile))
                       for discard_indices in _multi_discard_choices(relic.active_effects,
                                                                     len(state.discard_pile)))
    return tuple(actions)


def legal_actions(state: GameState) -> tuple[Action, ...]:
    if state.terminal:
        return ()
    if state.pending_enemy_target_effects:
        pending_target = state.pending_enemy_target_effects[0].effect.target
        indices = (_living_row_representatives(state)
                   if pending_target == Target.CHOSEN_ENEMY_ROW
                   else state.living_enemy_indices())
        return tuple(ChooseEnemyTarget(index) for index in indices)
    if state.pending_scry_autoplay is not None:
        return _scry_autoplay_actions(state, state.pending_scry_autoplay)
    if state.pending_purchase_offer is not None:
        offer = state.pending_purchase_offer
        buy = ((BuyPurchaseOffer(),)
               if state.player_gold >= offer.price
               and (offer.kind != "relic" or
                    (offer.key in state.relic_catalog
                     and all(relic.key != offer.key for relic in state.relics)))
               else ())
        return buy + (DiscardPurchaseOffer(),)
    if state.pending_courier_deck_choice:
        kinds = ("relic",) if any(relic.prevents_potion_obtain
                                  for relic in state.relics) else ("potion", "relic")
        return tuple(ChooseCourierDeck(kind) for kind in kinds)
    if state.pending_potions:
        claims = (tuple(ClaimPendingPotion(index)
                        for index in range(len(state.pending_potions)))
                  if len(state.potions) < state.potion_capacity else ())
        pending_discards = tuple(DiscardPendingPotion(index)
                                 for index in range(len(state.pending_potions)))
        discards = tuple(DiscardPotion(index) for index in range(len(state.potions)))
        uses = tuple(UsePotion(index, indices, discard_index, discard_indices,
                               enemy_index)
                     for index, potion in enumerate(state.potions)
                     if potion.effects and not any(effect.type == EffectType.SELECT_DIE_ROLL
                                                   for effect in potion.effects)
                     for indices in _hand_choices(potion.effects, len(state.hand))
                     for discard_index in _discard_choices(potion.effects,
                                                           len(state.discard_pile))
                     for discard_indices in _multi_discard_choices(potion.effects,
                                                                   len(state.discard_pile))
                     for enemy_index in _potion_enemy_choices(state, potion))
        return claims + pending_discards + discards + uses + _active_relic_actions(state)
    if state.pending_card_options:
        return tuple(ChooseCardOption(index)
                     for index in range(len(state.pending_card_options)))
    if state.pending_scry_cards:
        return tuple(ChooseScryDiscards(indices)
                     for count in range(len(state.pending_scry_cards) + 1)
                     for indices in combinations(range(len(state.pending_scry_cards)), count))
    if state.pending_retain_choice:
        candidates = tuple(index for index, key in enumerate(state.hand)
                           if not state.cards[key].retain
                           and index not in state.forced_retain_hand_indices)
        capacity = (len(candidates) if state.temporary_retain_all else
                    state.chosen_retain_capacity +
                    state.temporary_chosen_retain_capacity)
        return tuple(ChooseRetainCards(indices)
                     for count in range(min(capacity, len(candidates)) + 1)
                     for indices in combinations(candidates, count))
    if state.shivs > 5:
        return (tuple(UseShiv(index) for index in state.living_enemy_indices())
                + (DiscardExcessShiv(),))
    if state.pending_discard_count:
        if state.pending_discard_count == 1:
            return tuple(DiscardCard(index) for index in range(len(state.hand)))
        return tuple(DiscardCards(indices) for indices in
                     combinations(range(len(state.hand)), state.pending_discard_count))
    if state.pending_hand_to_draw_top:
        return tuple(PutHandCardOnDrawTop(index) for index in range(len(state.hand)))
    if state.pending_draw_search_count:
        return tuple(ChooseDrawPileCards(indices) for indices in
                     combinations(range(len(state.draw_pile)),
                                  state.pending_draw_search_count))
    if state.pending_draw_double_play:
        return tuple(ChooseDrawPileCardToPlayTwice(index)
                     for index, key in enumerate(state.draw_pile)
                     if _can_play_twice(state.cards[key]))
    if state.pending_exhaust_choice:
        return tuple(ChooseExhaustCard(index) for index, key
                     in enumerate(state.exhaust_pile)
                     if state.cards[key].recoverable_from_exhaust)
    if state.pending_skill_replay is not None or state.pending_attack_replay is not None:
        attack_replay = state.pending_attack_replay
        card = state.cards[attack_replay.card_key if attack_replay is not None
                           else state.pending_skill_replay]
        energy = (attack_replay.x_energy if attack_replay is not None
                  else state.pending_skill_x_energy)
        choice_effects = card.effects
        if any(effect.type == EffectType.PLAY_COPY_LAST_CARD_AT_X_COST
               for effect in card.effects):
            source = (None if energy is None else
                      _last_copyable_card_at_cost(state, energy))
            if source is not None:
                choice_effects = source.effects
        chosen_orb_effects = (
            effect for effect in choice_effects
            if effect.type in _ORB_CHOICE_EFFECTS
        )
        needs_orb = any(
            (effect.x_repeat_per_energy * _effective_x_energy(state, energy)
             + effect.x_bonus_repeats > 0)
            if effect.x_repeat_per_energy else
            (effect.amount + effect.x_amount_per_energy
             * _effective_x_energy(state, energy or 0) > 0)
            for effect in chosen_orb_effects
        )
        if not needs_orb or not state.orbs:
            orb_choices = (None,)
        elif len({orb.key for orb in state.orbs}) == 1:
            orb_choices = (0,)
        else:
            orb_choices = range(len(state.orbs))
        enemy_choices = (state.living_enemy_indices()
                         if _card_effects_need_enemy_choice(choice_effects)
                         else (0,))
        return tuple(ReplayCard(orb, indices, discard_index, energy,
                                discard_indices, enemy_index, other_enemy_index)
                     for orb in orb_choices
                     for indices in _hand_choices(choice_effects, len(state.hand))
                     for discard_index in _discard_choices(choice_effects,
                                                          len(state.discard_pile))
                     for discard_indices in _multi_discard_choices(choice_effects,
                                                                   len(state.discard_pile))
                     for enemy_index in enemy_choices
                     for other_enemy_index in _other_enemy_choices(
                         state, choice_effects, enemy_index))
    if not state.die_roll_locked:
        modifiers = tuple(UseRelic(index)
                          for index, relic in enumerate(state.relics)
                          if state.relic_uses[index] < relic.active_uses_per_combat
                          and (not relic.active_requires_player_hp_loss or
                               state.player_lost_hp_this_combat)
                          and (not relic.active_requires_power_played_this_turn or
                               state.power_cards_played_this_turn > 0)
                          and relic.active_effects
                          and all(effect.type in _DIE_MODIFIERS
                                  for effect in relic.active_effects))
        selectors = (tuple(SelectDieRoll(roll) for roll in range(1, 7))
                     if any(effect.type == EffectType.SELECT_DIE_ROLL
                            for potion in state.potions for effect in potion.effects)
                     else ())
        couriers = tuple(UseRelic(index)
                         for index, relic in enumerate(state.relics)
                         if any(effect.type == EffectType.OFFER_COURIER_PURCHASE
                                for effect in relic.active_effects)
                         and state.relic_uses[index] < relic.active_uses_per_combat)
        return modifiers + selectors + couriers + (LockDieRoll(),)
    if state.die_copy_any or state.die_copy_two:
        copies = tuple(
            CopyDieAbility(index, option_index, indices)
            for index, relic in enumerate(state.relics)
            if relic.die_ability_effects or relic.die_ability_options
            for option_index in range(
                1 if state.die_copy_two and relic.die_two_compatible else
                len(relic.die_ability_options) or 1)
            if state.die_copy_any or relic.die_two_compatible
            for effects in ((relic.die_two_ability_effects
                             if state.die_copy_two and relic.die_two_compatible
                             and relic.die_two_ability_effects else
                             relic.die_ability_options[option_index]
                             if relic.die_ability_options else relic.die_ability_effects),)
            if all(effect.min_chosen_cards <= len(state.hand) for effect in effects)
            for indices in _hand_choices(effects, len(state.hand))
        )
        declines = ((DeclineTwoDieCopy(),) if state.die_copy_two else ()) + (
            (DeclineDieCopy(),) if state.die_copy_any else ())
        manual_play_state = state.clone()
        manual_play_state.die_copy_any = 0
        manual_play_state.die_copy_two = 0
        manual_plays = tuple(action for action in legal_actions(manual_play_state)
                             if isinstance(action, PlayCard))
        return copies + declines + manual_plays
    if state.pending_autoplay_cards and not state.autoplay_card_selected:
        return tuple(ChooseAutoplayOrder((index,))
                     for index in range(len(state.pending_autoplay_cards)))
    if state.autoplay_queue:
        key = state.autoplay_queue[0]
        card = state.cards[key]
        if not _queued_card_playable(state, card):
            return (PlayQueuedCard(),)
        hand_count = len(state.hand) - int(key in state.hand)
        return _queued_card_actions(state, card, hand_count)
    if state.autoplay_chain_remaining:
        return (ContinueAutoplay(),)
    if state.pending_end_turn_after_autoplay:
        return (ResolvePendingEndTurn(),)
    if state.pending_end_turn_hand_order:
        indices = tuple(i for i, key in enumerate(state.hand)
                        if state.cards[key].end_turn_effects)
        def unique_orders(remaining: tuple[int, ...]):
            if not remaining:
                yield ()
                return
            seen: set[str] = set()
            for index in remaining:
                key = state.hand[index]
                if key in seen:
                    continue
                seen.add(key)
                for suffix in unique_orders(tuple(i for i in remaining if i != index)):
                    yield (index,) + suffix
        return tuple(ChooseEndTurnHandOrder(order) for order in unique_orders(indices))
    playable = []
    next_card_requirement = _next_card_energy_requirement(state)
    card_play_blocked = any(
        (power.blocks_card_play and state.power_stacks.get(key, 0) > 0)
        or (power.card_play_budget and state.power_stacks.get(key, 0) <= 0)
        for key, power in state.player_power_definitions.items())
    for i, key in enumerate(state.hand):
        if card_play_blocked:
            break
        card = state.cards[key]
        free_power_keys = _free_power_keys(state, card)
        cost = (0 if i in state.free_hand_indices or free_power_keys or
                (card.is_skill and _active_power_has(state, "free_skills")) else
                next_card_requirement if next_card_requirement is not None else
                _effective_card_cost(state, card,
                                     retained_last_turn=i in state.retained_hand_indices))
        if (not card.playable or (cost != -1 and cost > state.energy + state.miracles)
                or (next_card_requirement is not None
                    and next_card_requirement > state.energy + state.miracles)):
            continue
        if (card.blocked_by_power is not None
                and state.power_stacks.get(card.blocked_by_power.key, 0)):
            continue
        if card.attack_only_hand and any(not state.cards[held].is_attack
                                         for held in state.hand):
            continue
        if card.requires_no_other_attacks and any(
                j != i and state.cards[held].is_attack
                for j, held in enumerate(state.hand)):
            continue
        if card.requires_empty_draw_pile and state.draw_pile:
            continue
        if card.cost == -1 and next_card_requirement is not None:
            energy_choices = (next_card_requirement,)
        elif card.cost == -1 and (i in state.free_hand_indices or free_power_keys or
                                (card.is_skill and _active_power_has(state, "free_skills"))):
            energy_choices = (0,)
        elif cost == -1:
            energy_choices = range(card.min_x_energy, state.energy + state.miracles + 1)
        else:
            energy_choices = (None,)
        for energy in energy_choices:
            choice_effects = card.effects
            if any(effect.type == EffectType.PLAY_COPY_LAST_CARD_AT_X_COST
                   for effect in card.effects):
                source = (None if energy is None else
                          _last_copyable_card_at_cost(state, energy))
                if source is None:
                    continue
                choice_effects = source.effects
            chosen_orb_effects = (
                effect for effect in choice_effects
                if effect.type in _ORB_CHOICE_EFFECTS
            )
            needs_orb = any(
                (effect.x_repeat_per_energy * _effective_x_energy(state, energy)
                 + effect.x_bonus_repeats > 0)
                if effect.x_repeat_per_energy else
                (effect.amount + effect.x_amount_per_energy
                 * _effective_x_energy(state, energy or 0) > 0)
                for effect in chosen_orb_effects
            )
            if not needs_orb or not state.orbs:
                orb_choices = (None,)
            elif len({orb.key for orb in state.orbs}) == 1:
                orb_choices = (0,)
            else:
                orb_choices = range(len(state.orbs))
            enemy_choices = (state.living_enemy_indices()
                             if _card_effects_need_enemy_choice(choice_effects)
                             else (0,))
            playable.extend(PlayCard(i, orb, energy, indices, discard_index,
                                     discard_indices, enemy_index, other_enemy_index)
                            for orb in orb_choices
                            for indices in _hand_choices(choice_effects, len(state.hand) - 1)
                            for discard_index in _discard_choices(choice_effects,
                                                                 len(state.discard_pile))
                            for discard_indices in _multi_discard_choices(choice_effects,
                                                                          len(state.discard_pile))
                            for enemy_index in enemy_choices
                            for other_enemy_index in _other_enemy_choices(
                                state, choice_effects, enemy_index))
    loop_slots = [i for i, orb in enumerate(state.orbs) if orb.loop_eligible]
    if not state.orb_loops or not loop_slots:
        end_turns = (EndTurn(),)
    elif len({state.orbs[i].key for i in loop_slots}) == 1:
        end_turns = (EndTurn((loop_slots[0],) * len(state.orb_loops)),)
    else:
        end_turns = tuple(EndTurn(choices) for choices in
                          product(loop_slots, repeat=len(state.orb_loops)))
    if state.player_metallicize and any(
            state.cards[key].end_turn_effects for key in state.hand):
        end_turns += tuple(EndTurn(action.orb_choices, True)
                           for action in end_turns)
    potion_actions = tuple(UsePotion(index, indices, discard_index, discard_indices,
                                     enemy_index)
                           for index, potion in enumerate(state.potions)
                           if potion.effects and not any(effect.type == EffectType.SELECT_DIE_ROLL
                                      for effect in potion.effects)
                           for indices in _hand_choices(potion.effects, len(state.hand))
                           for discard_index in _discard_choices(potion.effects,
                                                                 len(state.discard_pile))
                           for discard_indices in _multi_discard_choices(potion.effects,
                                                                         len(state.discard_pile))
                           for enemy_index in _potion_enemy_choices(state, potion))
    relic_actions = _active_relic_actions(state)
    power_actions = tuple(UsePower(key) for key, power in state.player_power_definitions.items()
                          if state.power_stacks.get(key, 0) > 0 and power.active_effects
                          and state.power_uses_this_turn.get(key, 0) < power.active_uses_per_turn)
    shiv_actions = (tuple(UseShiv(index) for index in state.living_enemy_indices())
                    if state.shivs else ())
    miracle_actions = (UseMiracle(),) if state.miracles else ()
    return tuple(playable) + potion_actions + relic_actions + power_actions + shiv_actions + miracle_actions + end_turns


_HAND_CHOICE_EFFECTS = (EffectType.EXHAUST_CHOSEN_CARDS,
                        EffectType.EXHAUST_CHOSEN_CARD_FOR_COST_ENERGY,
                        EffectType.DISCARD_ANY_HAND)
_DISCARD_CHOICE_EFFECTS = (EffectType.MOVE_CHOSEN_DISCARD_TO_DRAW_TOP,
                           EffectType.MOVE_CHOSEN_DISCARD_TO_HAND)
_MULTI_DISCARD_CHOICE_EFFECTS = (EffectType.MOVE_CHOSEN_DISCARD_TO_HAND_RETAIN,)
_ORB_CHOICE_EFFECTS = (EffectType.EVOKE_ORB, EffectType.RECURSE_ORB)


def _hand_choices(effects: tuple[Effect, ...], hand_count: int) -> tuple[tuple[int, ...], ...]:
    choice = next((effect for effect in effects
                   if effect.type in _HAND_CHOICE_EFFECTS), None)
    maximum = min(choice.amount, hand_count) if choice is not None else 0
    minimum = min(choice.min_chosen_cards, hand_count) if choice is not None else 0
    return tuple(indices for count in range(minimum, maximum + 1)
                 for indices in combinations(range(hand_count), count))


def _discard_choices(effects: tuple[Effect, ...], discard_count: int):
    needs_choice = any(effect.type in _DISCARD_CHOICE_EFFECTS for effect in effects)
    return range(discard_count) if needs_choice and discard_count else (None,)


def _multi_discard_choices(effects: tuple[Effect, ...], discard_count: int) -> tuple[tuple[int, ...], ...]:
    choice = next((effect for effect in effects
                   if effect.type in _MULTI_DISCARD_CHOICE_EFFECTS), None)
    if choice is None:
        return ((),)
    return tuple(combinations(range(discard_count), min(choice.amount, discard_count)))


def _queued_card_actions(state: GameState, card: CardDefinition,
                         hand_count: int, *, default_enemy: int = 0) -> tuple[PlayQueuedCard, ...]:
    chosen_orb_effects = tuple(effect for effect in card.effects
                               if effect.type in _ORB_CHOICE_EFFECTS)
    needs_orb = any(effect.x_bonus_repeats or effect.amount
                    for effect in chosen_orb_effects)
    if not needs_orb or not state.orbs:
        orb_choices = (None,)
    elif len({orb.key for orb in state.orbs}) == 1:
        orb_choices = (0,)
    else:
        orb_choices = range(len(state.orbs))
    enemy_choices = (state.living_enemy_indices()
                     if _card_effects_need_enemy_choice(card.effects) else (default_enemy,))
    return tuple(PlayQueuedCard(orb, indices, discard_index,
                                discard_indices, enemy_index, other_enemy_index)
                 for orb in orb_choices
                 for indices in _hand_choices(card.effects, hand_count)
                 for discard_index in _discard_choices(card.effects,
                                                      len(state.discard_pile))
                 for discard_indices in _multi_discard_choices(card.effects,
                                                               len(state.discard_pile))
                 for enemy_index in enemy_choices
                 for other_enemy_index in _other_enemy_choices(
                     state, card.effects, enemy_index))


def _committed_die_adjustment_index(state: GameState) -> int | None:
    for index, relic in enumerate(state.relics):
        if (state.relic_uses[index] >= relic.active_uses_per_combat
                or not relic.active_effects):
            continue
        effect_type = relic.active_effects[0].type
        if effect_type not in (EffectType.ADJUST_DIE_UP, EffectType.ADJUST_DIE_DOWN):
            continue
        step = 1 if effect_type == EffectType.ADJUST_DIE_UP else -1
        if state.enemy_roll == (state.initial_die_roll - 1 + step) % 6 + 1:
            return index
    return None


def _last_copyable_card_at_cost(state: GameState, cost: int) -> CardDefinition | None:
    return next((played for played in reversed(state.played_cards_this_turn)
                 if (played.is_attack or played.is_skill)
                 and (played.copyable or played.copyable_by_history)
                 and played.cost == cost), None)


def _can_play_twice(card: CardDefinition) -> bool:
    return ((card.is_attack or card.is_skill)
            and card.copyable and card.replayable)


def _forced_replay_target(state: GameState, action: PlayCard) -> PlayCard:
    living = state.living_enemy_indices()
    if action.enemy_index not in living and len(living) == 1:
        return replace(action, enemy_index=living[0])
    return action


def _attack_replay_has_choice(state: GameState, card: CardDefinition,
                              remaining: int, prior: PlayCard | ReplayCard) -> bool:
    if remaining <= 0 or not card.is_attack:
        return False
    if (_card_effects_need_enemy_choice(card.effects)
            and len(state.living_enemy_indices()) > 1):
        return True
    choice_types = ()
    if state.hand or prior.hand_indices:
        choice_types += _HAND_CHOICE_EFFECTS
    if state.discard_pile or prior.discard_index is not None or prior.discard_indices:
        choice_types += _DISCARD_CHOICE_EFFECTS + _MULTI_DISCARD_CHOICE_EFFECTS
    if state.orbs or prior.orb_index is not None:
        choice_types += _ORB_CHOICE_EFFECTS
    return any(effect.type in choice_types for effect in card.effects)


def _finish_attack_status(state: GameState, *, weak_consumed: bool) -> None:
    if not weak_consumed:
        state.player_weak = max(0, state.player_weak - 1)
        _sync_status_power(state, player=True, status_effect=EffectType.APPLY_WEAK,
                           amount=state.player_weak)
    if state.next_attack_strength:
        state.player_strength = max(0, state.player_strength
                                    - state.next_attack_strength)
        state.next_attack_strength = 0
    expired = tuple(key for key, power in state.player_power_definitions.items()
                    if any(effect.type == EffectType.GAIN_NEXT_ATTACK_STRENGTH
                           for effect in power.stack_effects))
    for key in expired:
        state.power_stacks.pop(key, None)
        state.player_power_definitions.pop(key, None)
    if expired:
        state.active_powers = [source for source in state.active_powers
                               if not any(effect.type == EffectType.APPLY_POWER
                                          and effect.power is not None
                                          and effect.power.key in expired
                                          for effect in state.cards[source].effects)]


def _consume_enemy_vulnerable(state: GameState) -> None:
    state.enemy_vulnerable = max(0, state.enemy_vulnerable - 1)
    _sync_status_power(state, player=False, status_effect=EffectType.APPLY_VULNERABLE,
                       amount=state.enemy_vulnerable)


def _vulnerable_targets(state: GameState, target: Target) -> set[int]:
    active = state.active_enemy_index
    if target == Target.ENEMY:
        return {active} if state.enemy_vulnerable else set()
    if target in (Target.ALL_ENEMIES, Target.ENEMY_ROW):
        return {
            index for index in state.living_enemy_indices()
            if (target == Target.ALL_ENEMIES or index == active
                or index == state.boss_enemy_index
                or state.enemy_members[index].row == state.enemy_row)
            and (state.enemy_vulnerable if index == active
                 else state.enemy_members[index].vulnerable)
        }
    return set()


def _attack_effect_vulnerable_targets(state: GameState, effect: Effect) -> set[int]:
    if effect.type in (EffectType.DEAL_DAMAGE,
                       EffectType.DEAL_DAMAGE_PER_RESOURCE,
                       EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE,
                       EffectType.DEAL_DAMAGE_EQUAL_BLOCK,
                       EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED,
                       EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED,
                       EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE,
                       EffectType.DEAL_DAMAGE_PER_ORB,
                       EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND):
        return _vulnerable_targets(state, effect.target)
    return set()


def _consume_enemy_vulnerable_targets(state: GameState, indices: set[int]) -> None:
    for index in sorted(indices):
        with _target_enemy(state, index):
            _consume_enemy_vulnerable(state)


def _finish_pending_attack_status(state: GameState) -> None:
    if (not state.pending_attack_status_cleanup
            or any(item.attack for item in state.pending_enemy_target_effects)):
        return
    _consume_enemy_vulnerable_targets(state, state.pending_attack_vulnerable_targets)
    state.pending_attack_vulnerable_targets.clear()
    state.pending_attack_status_cleanup = False
    _finish_attack_status(state, weak_consumed=state.pending_attack_weak_consumed)
    state.pending_attack_weak_consumed = False


def _finish_card_play_triggers(state: GameState, trigger: Trigger | None,
                               power_stacks_at_play: dict[str, int],
                               relic_count_at_play: int) -> None:
    if trigger is not None:
        _trigger(state, trigger, power_stacks_at_trigger=power_stacks_at_play,
                 relic_count_at_trigger=relic_count_at_play)
    _trigger(state, Trigger.CARD_PLAYED,
             power_stacks_at_trigger=power_stacks_at_play,
             relic_count_at_trigger=relic_count_at_play)


def _finish_pending_card_play_triggers(state: GameState) -> None:
    while (state.pending_card_play_triggers and not state.pending_scry_cards
           and not state.pending_enemy_target_effects and not state.pending_draw_count):
        continuation = state.pending_card_effect_continuation
        unfinished_plays = set()
        while continuation is not None:
            unfinished_plays.add(continuation.card_play_id)
            continuation = continuation.scry_parent
        pending = state.pending_card_play_triggers
        ready = next((item for item in pending if item.play_id not in unfinished_plays), None)
        if ready is None:
            return
        state.pending_card_play_triggers = tuple(item for item in pending if item is not ready) or None
        _finish_card_play_triggers(state, ready.trigger, ready.power_stacks, ready.relic_count)


def _resolve_other_enemy_effect(state: GameState, effect: Effect,
                                card: CardDefinition, action: PlayCard | ReplayCard,
                                *, was_retained_last_turn: bool,
                                defeated_targets: set[int]) -> None:
    if action.other_enemy_index is None:
        return
    with _target_enemy(state, action.other_enemy_index):
        if state.enemy_hp <= 0 or state.enemy_escaped:
            return
        vulnerable = state.enemy_vulnerable > 0
        defeated_targets.clear()
        _resolve(
            state, replace(effect, target=Target.ENEMY),
            attack=card.is_attack, card_effect=True, card=card,
            was_retained_last_turn=was_retained_last_turn,
            x_energy=action.x_energy,
            defeated_targets=defeated_targets)
        if card.is_attack and vulnerable:
            state.enemy_vulnerable = max(0, state.enemy_vulnerable - 1)
            _sync_status_power(state, player=False,
                               status_effect=EffectType.APPLY_VULNERABLE,
                               amount=state.enemy_vulnerable)


def _play_card_effects(state: GameState, card: CardDefinition,
                       action: PlayCard | ReplayCard, *,
                       was_retained_last_turn: bool = False,
                       played_cost: int | None = None,
                       count_for_card_play_budget: bool = True
                       ) -> tuple[tuple[Effect, ...], int, bool,
                                  tuple[EffectSnapshot | None, ...], frozenset[int]]:
    previous_card_play_id = state.current_card_play_id
    state.next_card_play_id += 1
    card_play_id = state.next_card_play_id
    state.current_card_play_id = card_play_id
    previous_play_cost = state.current_play_cost
    state.current_play_cost = (_effective_card_cost(state, card)
                               if played_cost is None else played_cost)
    card_play_trigger = (Trigger.POWER_CARD_PLAYED if card.power else
                         Trigger.SKILL_CARD_PLAYED if card.is_skill else None)
    power_stacks_at_play = state.power_stacks.copy()
    relic_count_at_play = len(state.relics)
    if card.power:
        state.powers_played_this_combat += 1
        state.power_cards_played_this_turn += 1
    hand_was_nonempty_before_effects = bool(state.hand)
    snapshots: dict[int, EffectSnapshot] = {}
    for index, effect in enumerate(card.effects):
        if not effect.snapshot_before_effects:
            continue
        if effect.type not in (EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED,
                               EffectType.DEAL_DAMAGE_PER_ORB,
                               EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND):
            snapshots[index] = max(0, effect.amount + state.player_dexterity)
        elif effect.target in (Target.CHOSEN_ENEMY, Target.CHOSEN_ENEMY_ROW,
                               Target.ENEMY_ROW, Target.ALL_ENEMIES):
            damage_by_enemy = []
            for enemy_index in state.living_enemy_indices():
                with _target_enemy(state, enemy_index):
                    amount = _outgoing_damage(
                        state, effect, attack=card.is_attack, card=card,
                        was_retained_last_turn=was_retained_last_turn)
                damage_by_enemy.append((enemy_index, amount))
            snapshots[index] = tuple(damage_by_enemy)
        else:
            snapshots[index] = _outgoing_damage(
                state, effect, attack=card.is_attack, card=card,
                was_retained_last_turn=was_retained_last_turn)
    vulnerable_used: set[int] = set()
    weak_consumed = False
    defeated_targets: set[int] = set()
    remaining_effects: tuple[Effect, ...] = ()
    remaining_snapshots: tuple[EffectSnapshot | None, ...] = ()
    for index, effect in enumerate(card.effects):
        if effect.target == Target.OTHER_ENEMY:
            _resolve_other_enemy_effect(
                state, effect, card, action,
                was_retained_last_turn=was_retained_last_turn,
                defeated_targets=defeated_targets)
        else:
            if effect.type == EffectType.THROW_ALL_SHIVS and card.is_attack:
                _consume_enemy_vulnerable_targets(state, vulnerable_used)
                vulnerable_used.clear()
                state.player_weak = max(0, state.player_weak - 1)
                _sync_status_power(state, player=True, status_effect=EffectType.APPLY_WEAK,
                                   amount=state.player_weak)
                weak_consumed = True
            if effect.type == EffectType.APPLY_VULNERABLE and vulnerable_used:
                reapplied = vulnerable_used & _vulnerable_targets(state, effect.target)
                _consume_enemy_vulnerable_targets(state, reapplied)
                vulnerable_used.difference_update(reapplied)
            if card.is_attack:
                vulnerable_used.update(_attack_effect_vulnerable_targets(state, effect))
            previous_defeats, defeated_targets = defeated_targets, set()
            _resolve(
                state, effect, attack=card.is_attack, card_effect=True, card=card,
                was_retained_last_turn=was_retained_last_turn,
                orb_index=action.orb_index, x_energy=action.x_energy,
                chosen_hand_indices=action.hand_indices,
                chosen_discard_index=action.discard_index,
                chosen_discard_indices=action.discard_indices,
                chosen_other_enemy_index=action.other_enemy_index,
                snapshot_amount=snapshots.get(index),
                hand_was_nonempty_before_effects=hand_was_nonempty_before_effects,
                previous_defeated_targets=previous_defeats,
                defeated_targets=defeated_targets)
        if (state.pending_scry_cards or state.pending_draw_count
                or state.pending_enemy_target_effects):
            remaining_effects = card.effects[index + 1:]
            if snapshots:
                remaining_snapshots = tuple(
                    snapshots.get(i) for i in range(index + 1, len(card.effects)))
            break
    deferred_attack_target = any(
        pending.attack and pending.card is card
        and pending.effect.type in (EffectType.DEAL_DAMAGE,
                                    EffectType.DEAL_DAMAGE_PER_ORB)
        for pending in state.pending_enemy_target_effects)
    if vulnerable_used:
        if deferred_attack_target or remaining_effects:
            state.pending_attack_vulnerable_targets.update(vulnerable_used)
        else:
            _consume_enemy_vulnerable_targets(state, vulnerable_used)
    if card.is_attack:
        if deferred_attack_target or remaining_effects:
            state.pending_attack_status_cleanup = True
            state.pending_attack_weak_consumed = weak_consumed
        else:
            _finish_attack_status(state, weak_consumed=weak_consumed)
        state.attacks_played_this_turn += 1
    state.cards_played_this_turn += 1
    state.played_cards_this_turn += (card,)
    if (state.pending_scry_cards or state.pending_draw_count
            or state.pending_enemy_target_effects):
        state.pending_card_play_triggers = (state.pending_card_play_triggers or ()) + (
            PendingCardPlayTriggers(card_play_id, card_play_trigger,
                                    power_stacks_at_play, relic_count_at_play),
        )
    else:
        _finish_card_play_triggers(state, card_play_trigger,
                                   power_stacks_at_play, relic_count_at_play)
    if count_for_card_play_budget and CardTag.SHIV not in card.tags:
        for key, power in state.player_power_definitions.items():
            if power.card_play_budget:
                state.power_stacks[key] = max(0, state.power_stacks.get(key, 0) - 1)
    _consume_card_play_powers(state)
    state.current_play_cost = previous_play_cost
    state.current_card_play_id = previous_card_play_id
    return (remaining_effects, card_play_id, hand_was_nonempty_before_effects,
            remaining_snapshots, frozenset(defeated_targets))


def _resume_card_effect_continuation(state: GameState) -> None:
    continuation = state.pending_card_effect_continuation
    if continuation is None:
        return
    state.pending_card_effect_continuation = None
    original_card = state.cards[continuation.card_key]
    card = continuation.scry_autoplay_card or original_card
    previous_card_play_id = state.current_card_play_id
    previous_play_cost = state.current_play_cost
    state.current_card_play_id = continuation.card_play_id
    state.current_play_cost = continuation.played_cost
    defeated_targets = set(continuation.previous_defeated_targets)
    for index, effect in enumerate(continuation.remaining_effects):
        if effect.target == Target.OTHER_ENEMY:
            _resolve_other_enemy_effect(
                state, effect, card, continuation.action,
                was_retained_last_turn=continuation.was_retained_last_turn,
                defeated_targets=defeated_targets)
        else:
            target_index = (continuation.chosen_row_index
                            if effect.reuse_previous_row_target else None)
            if effect.reuse_previous_row_target and target_index is None:
                raise ValueError("reused row target has no previous choice")
            effect_enemy_index = target_index
            if effect_enemy_index is None:
                effect_enemy_index = continuation.current_enemy_index
            with (_target_enemy(state, effect_enemy_index)
                  if effect_enemy_index is not None else nullcontext()):
                resolved_effect = (replace(effect, target=Target.ENEMY_ROW,
                                           reuse_previous_row_target=False)
                                   if target_index is not None else effect)
                if card.is_attack:
                    used = state.pending_attack_vulnerable_targets
                    if resolved_effect.type == EffectType.APPLY_VULNERABLE and used:
                        reapplied = used & _vulnerable_targets(state, resolved_effect.target)
                        _consume_enemy_vulnerable_targets(state, reapplied)
                        used.difference_update(reapplied)
                    used.update(_attack_effect_vulnerable_targets(state, resolved_effect))
                previous_defeats, defeated_targets = defeated_targets, set()
                _resolve(
                         state, resolved_effect,
                         attack=card.is_attack, card_effect=True, card=card,
                         was_retained_last_turn=continuation.was_retained_last_turn,
                         orb_index=continuation.action.orb_index,
                         x_energy=continuation.action.x_energy,
                         chosen_hand_indices=continuation.action.hand_indices,
                         chosen_discard_index=continuation.action.discard_index,
                         chosen_discard_indices=continuation.action.discard_indices,
                         chosen_other_enemy_index=continuation.action.other_enemy_index,
                         snapshot_amount=(continuation.remaining_snapshots[index]
                                          if continuation.remaining_snapshots else None),
                         hand_was_nonempty_before_effects=(
                             continuation.hand_was_nonempty_before_effects),
                         previous_defeated_targets=previous_defeats,
                         defeated_targets=defeated_targets)
        if (state.pending_scry_cards or state.pending_draw_count
                or state.pending_enemy_target_effects):
            state.pending_card_effect_continuation = replace(
                continuation, remaining_effects=continuation.remaining_effects[index + 1:],
                remaining_snapshots=continuation.remaining_snapshots[index + 1:],
                previous_defeated_targets=frozenset(defeated_targets))
            state.current_card_play_id = previous_card_play_id
            state.current_play_cost = previous_play_cost
            return
    state.current_card_play_id = previous_card_play_id
    state.current_play_cost = previous_play_cost
    if card.is_attack:
        _finish_pending_attack_status(state)
    if continuation.scry_autoplay_card is not None:
        state.pending_card_effect_continuation = continuation.scry_parent
        state.pending_scry_discards += continuation.scry_discards_after
        _finish_pending_card_play_triggers(state)
        _place_played_card(state, original_card)
        return
    _finish_pending_card_play_triggers(state)
    if continuation.repetitions_left and not state.pending_enemy_target_effects:
        _flush_deferred_effects(state)
    if (continuation.repetitions_left and not state.terminal
            and (continuation.defer_attack_replays
            or _attack_replay_has_choice(state, card,
                                         continuation.repetitions_left,
                                         continuation.action))):
        state.pending_attack_replay = PendingAttackReplay(
            continuation.card_key, continuation.repetitions_left,
            continuation.action.x_energy,
            continuation.was_retained_last_turn,
            continuation.played_cost, continuation.exhaust_due_to_power)
        state.current_play_miracles = None
        state.resolving_autoplay_card = False
        return
    for replay_index in range(continuation.repetitions_left):
        if state.terminal:
            break
        play_action = (_forced_replay_target(state, continuation.action)
                       if isinstance(continuation.action, PlayCard)
                       else continuation.action)
        with (_target_enemy(state, play_action.enemy_index)
              if isinstance(play_action, PlayCard) else nullcontext()):
            remaining, card_play_id, hand_was_nonempty, snapshots, defeats = _play_card_effects(
                state, card, play_action,
                was_retained_last_turn=continuation.was_retained_last_turn,
                played_cost=continuation.played_cost)
        if (state.pending_scry_cards or state.pending_draw_count
                or state.pending_enemy_target_effects):
            state.pending_card_effect_continuation = replace(
                continuation, remaining_effects=remaining,
                card_play_id=card_play_id,
                hand_was_nonempty_before_effects=hand_was_nonempty,
                remaining_snapshots=snapshots,
                previous_defeated_targets=defeats,
                repetitions_left=continuation.repetitions_left - replay_index - 1,
                current_enemy_index=(play_action.enemy_index
                                     if isinstance(play_action, PlayCard) else None))
            return
        remaining_replays = continuation.repetitions_left - replay_index - 1
        if remaining_replays:
            _flush_deferred_effects(state)
            if not state.terminal and _attack_replay_has_choice(
                    state, card, remaining_replays, play_action):
                state.pending_attack_replay = PendingAttackReplay(
                    continuation.card_key, remaining_replays,
                    continuation.action.x_energy,
                    continuation.was_retained_last_turn,
                    continuation.played_cost, continuation.exhaust_due_to_power)
                state.current_play_miracles = None
                state.resolving_autoplay_card = False
                return
    if continuation.skill_replay and not state.terminal:
        state.pending_skill_replay = continuation.card_key
        state.pending_skill_x_energy = continuation.action.x_energy
        state.pending_skill_was_retained_last_turn = continuation.was_retained_last_turn
        state.pending_skill_exhaust_due_to_power = continuation.exhaust_due_to_power
    else:
        _place_played_card(state, card,
                           exhaust_due_to_power=continuation.exhaust_due_to_power)
    state.current_play_miracles = None
    state.resolving_autoplay_card = False


def _play_virtual_attack(state: GameState, card: CardDefinition, *,
                         count_for_card_play_budget: bool = True) -> None:
    """Resolve an attack surrogate without counting it as a played hand card."""
    _play_card_effects(state, card, PlayCard(0),
                       count_for_card_play_budget=count_for_card_play_budget)
    state.cards_played_this_turn -= 1


def _use_shiv(state: GameState, card: CardDefinition, *, bonus_damage: int = 0) -> None:
    state.shivs -= 1
    boosted = replace(card, effects=tuple(
        replace(effect, amount=effect.amount + state.shiv_damage_bonus + bonus_damage)
        if effect.type == EffectType.DEAL_DAMAGE else effect
        for effect in card.effects
    ))
    _play_virtual_attack(state, boosted, count_for_card_play_budget=False)


def _place_played_card(state: GameState, card: CardDefinition, *,
                       exhaust_due_to_power: bool = False) -> None:
    if card.key in state.purged_queued_cards:
        state.purged_queued_cards.remove(card.key)
        state.cards.pop(card.key)
        return
    if state.current_play_attached:
        state.current_play_attached = False
        return
    if card.power:
        state.active_powers.append(card.key)
    elif card.exhaust or exhaust_due_to_power:
        _exhaust_card(state, card.key)
    elif card.rebound:
        state.draw_pile.append(card.key)
    else:
        state.discard_pile.append(card.key)


def _on_manual_discard(state: GameState, selected: tuple[str, ...]) -> None:
    for key in selected:
        state.discard_pile.append(key)
        state.cards_discarded_this_turn += 1
        for effect in state.cards[key].on_manual_discard_effects:
            _resolve(state, effect, card=state.cards[key])
        _trigger(state, Trigger.MANUAL_DISCARD)


def _discard_chosen_hand(state: GameState, indices: tuple[int, ...],
                         *, sort_by_cost_desc: bool = False) -> None:
    selected = tuple(state.hand[index] for index in indices)
    if sort_by_cost_desc:
        def sort_cost(index: int) -> int:
            cost = _effective_card_cost(
                state, state.cards[state.hand[index]],
                retained_last_turn=index in state.retained_hand_indices)
            return 10 - cost if cost < 0 else cost

        selected = tuple(state.hand[index] for index in sorted(
            indices, key=sort_cost, reverse=True))
    for index in reversed(indices):
        _pop_hand(state, index)
    state.pending_discard_count = 0
    _on_manual_discard(state, selected)
    if selected:
        _trigger(state, Trigger.DISCARD_ACTION)
    _advance_draw_discard_choices(state)


def _take_enemy_turn(state: GameState) -> None:
    if (state.enemy_hp <= 0 and not state.enemy_pending_lethal_move) or state.enemy_escaped:
        return
    _trigger(state, Trigger.ENEMY_TURN)
    if (state.terminal or (state.enemy_hp <= 0 and not state.enemy_pending_lethal_move)
            or state.enemy_escaped):
        return
    move = _current_enemy_move(state)
    if move is not None:
        for effect in move.effects:
            is_attack = _is_enemy_player_attack(effect)
            _resolve(state, effect, attack=is_attack)
            if is_attack:
                state.enemy_weak = max(0, state.enemy_weak - 1)
                _sync_status_power(state, player=False,
                                   status_effect=EffectType.APPLY_WEAK,
                                   amount=state.enemy_weak)
                state.player_vulnerable = max(0, state.player_vulnerable - 1)
                _sync_status_power(state, player=True,
                                   status_effect=EffectType.APPLY_VULNERABLE,
                                   amount=state.player_vulnerable)
    else:
        _resolve(state, Effect(EffectType.DEAL_DAMAGE, state.enemy_attack, Target.PLAYER),
                 attack=True)
        state.enemy_weak = max(0, state.enemy_weak - 1)
        _sync_status_power(state, player=False,
                           status_effect=EffectType.APPLY_WEAK,
                           amount=state.enemy_weak)
        state.player_vulnerable = max(0, state.player_vulnerable - 1)
        _sync_status_power(state, player=True,
                           status_effect=EffectType.APPLY_VULNERABLE,
                           amount=state.player_vulnerable)
    if state.enemy_pending_lethal_move and state.enemy_hp > 0:
        state.enemy_pending_lethal_move = False
    state.enemy_turns_taken += 1
    if isinstance(move, ScriptedEnemyMove):
        if move.next_move_index is not None:
            state.enemy_forced_move_index = move.next_move_index
        elif move.next_if_summons_alive is not None:
            has_living_summons = any(
                (state.enemy_summoner_index if index == state.active_enemy_index
                 else state.enemy_members[index].summoner_index) == state.active_enemy_index
                for index in state.living_enemy_indices()
                if index != state.active_enemy_index
            )
            state.enemy_forced_move_index = (
                move.next_if_summons_alive if has_living_summons
                else move.next_if_no_summons)
        else:
            state.enemy_forced_move_index = None
    if state.enemy_turns_taken > 1 and state.enemy_ritual:
        state.enemy_strength = min(8, max(0, state.enemy_strength
                                           + state.enemy_ritual))
    if not state.terminal and state.enemy_hp > 0:
        _trigger(state, Trigger.ENEMY_TURN_END)


def _finish_end_turn(state: GameState, chosen_retain_indices: tuple[int, ...] = ()) -> None:
    if state.attack_replays:
        _resolve(state, Effect(EffectType.CLEAR_ATTACK_REPLAY, 0, Target.SELF))
    if state.triple_attack_replays:
        _resolve(state, Effect(EffectType.CLEAR_ATTACK_TRIPLE, 0, Target.SELF))
    if state.skill_replays:
        _resolve(state, Effect(EffectType.CLEAR_SKILL_REPLAY, 0, Target.SELF))
    state.player_strength = max(0, state.player_strength - state.temporary_strength)
    state.temporary_strength = 0
    state.temporary_chosen_retain_capacity = 0
    state.temporary_retain_all = False
    chosen = set(chosen_retain_indices)
    retained = []
    exhausted = []
    for index, key in enumerate(state.hand):
        card = state.cards[key]
        if index in chosen or index in state.forced_retain_hand_indices:
            retained.append(key)
        elif card.ethereal:
            exhausted.append(key)
        elif card.retain:
            retained.append(key)
        else:
            state.discard_pile.append(key)
    state.hand = retained
    state.retained_hand_indices = set(range(len(retained)))
    state.free_hand_indices.clear()
    state.forced_retain_hand_indices.clear()
    for key in exhausted:
        _exhaust_card(state, key)
    if state.pending_enemy_target_effects:
        state.pending_end_turn_enemy_phase_after_enemy_choice = True
        return
    _finish_end_turn_enemy_phase(state)


def _finish_end_turn_enemy_phase(state: GameState) -> None:
    if not state.terminal:
        for enemy_index in state.living_enemy_indices():
            with _target_enemy(state, enemy_index):
                if not state.enemy_barricade:
                    state.enemy_block = 0
        enemy_order = []
        for enemy_index in state.combat_enemy_indices():
            with _target_enemy(state, enemy_index):
                move = _current_enemy_move(state)
                enemy_order.append((bool(move and move.acts_last), enemy_index))
        for _, enemy_index in sorted(enemy_order):
            with _target_enemy(state, enemy_index):
                _take_enemy_turn(state)
            if state.player_hp <= 0:
                break
    if not state.terminal:
        _revive_half_dead_enemies(state)
        _flush_deferred_effects(state)
        _start_turn(state)


def _activate_power(state: GameState, key: str) -> None:
    power = state.player_power_definitions[key]
    state.power_uses_this_turn[key] = state.power_uses_this_turn.get(key, 0) + 1
    stacks = state.power_stacks[key]
    for effect in power.active_effects:
        if state.terminal:
            break
        amount = effect.amount * stacks if power.active_scales_with_stacks else effect.amount
        _resolve(state, replace(effect, amount=amount))


def _finish_end_turn_hand_effects(state: GameState, hand_indices: tuple[int, ...],
                                  metallicize_after_cards: bool) -> None:
    if state.terminal:
        return
    for key in tuple(state.hand[index] for index in hand_indices):
        for effect in state.cards[key].end_turn_effects:
            _resolve(state, effect)
            if state.terminal:
                return
    if metallicize_after_cards:
        state.block += state.player_metallicize
    _trigger(state, Trigger.END_TURN)
    if state.terminal:
        return
    if STANCE_RULES[state.stance].end_turn_self_damage:
        _resolve(state, Effect(EffectType.DEAL_DAMAGE,
                               STANCE_RULES[state.stance].end_turn_self_damage,
                               Target.PLAYER, damage_kind=DamageKind.THORNS))
    if state.pending_enemy_target_effects:
        state.pending_finish_end_turn_after_enemy_choice = True
        return
    _finish_end_turn_after_effects(state)


def _finish_end_turn_after_effects(state: GameState) -> None:
    if state.terminal:
        return
    if ((state.temporary_retain_all or
         state.chosen_retain_capacity + state.temporary_chosen_retain_capacity)
            and any(not state.cards[key].retain for key in state.hand)):
        state.pending_retain_choice = True
    else:
        _finish_end_turn(state)


def _resolve_end_turn_events(state: GameState, orb_choices: tuple[int, ...],
                             cards_before_metallicize: bool = False) -> None:
    passive_orbs = tuple(state.orbs[slot]
                         for slot, repeats in zip(orb_choices, state.orb_loops)
                         for _ in range(repeats)) + tuple(state.orbs)
    _continue_end_turn_orb_passives(state, passive_orbs, cards_before_metallicize)


def _continue_end_turn_orb_passives(state: GameState,
                                   remaining_orbs: tuple[OrbDefinition, ...],
                                   cards_before_metallicize: bool) -> None:
    for index, orb in enumerate(remaining_orbs):
        if state.terminal or not state.living_enemy_indices():
            break
        _resolve_orb_effects(state, orb, evoke=False)
        if state.pending_enemy_target_effects:
            state.pending_end_turn_orb_continuation = EndTurnOrbContinuation(
                remaining_orbs[index + 1:], cards_before_metallicize)
            return
    _finish_end_turn_events_after_orbs(state, cards_before_metallicize)


def _finish_end_turn_events_after_orbs(state: GameState,
                                      cards_before_metallicize: bool) -> None:
    if state.terminal:
        return
    if not _has_poison_proccer(state) and (
            state.enemy_poison or any(member.poison for member in state.enemy_members)):
        _resolve(state, Effect(EffectType.PROC_POISON, 0, Target.ALL_ENEMIES))
    if state.terminal:
        return
    if not cards_before_metallicize:
        state.block += state.player_metallicize
    _trigger(state, Trigger.END_TURN_BEFORE_CARDS)
    if state.terminal:
        return
    if state.pending_enemy_target_effects:
        state.pending_end_turn_hand_effects_after_enemy_choice = True
        state.pending_end_turn_metallicize_after_cards = cards_before_metallicize
        return
    _continue_end_turn_hand_effects(state, cards_before_metallicize)


def _continue_end_turn_hand_effects(state: GameState,
                                    cards_before_metallicize: bool) -> None:
    if state.terminal:
        return
    indices = tuple(i for i, key in enumerate(state.hand)
                    if state.cards[key].end_turn_effects)
    if len({state.hand[index] for index in indices}) > 1:
        state.pending_end_turn_hand_order = True
        state.pending_end_turn_metallicize_after_cards = cards_before_metallicize
        return
    _finish_end_turn_hand_effects(state, indices, cards_before_metallicize)


def _resolve_played_card(state: GameState, card: CardDefinition,
                         action: PlayCard, *, cost: int,
                         was_retained_last_turn: bool = False,
                         exhaust_due_to_power: bool = False) -> None:
    repeat_count = 1
    if card.is_attack and _can_play_twice(card) and state.triple_attack_replays > 0:
        repeat_count = 3
        _resolve(state, Effect(EffectType.CLEAR_ATTACK_TRIPLE, 1, Target.SELF))
        _trigger(state, Trigger.ATTACK_REPLAY_USED)
    elif card.is_attack and _can_play_twice(card) and state.attack_replays > 0:
        repeat_count = 2
        _resolve(state, Effect(EffectType.CLEAR_ATTACK_REPLAY, 1, Target.SELF))
        _trigger(state, Trigger.ATTACK_REPLAY_USED)
    elif card.is_attack and _can_play_twice(card) and state.echo_form_uses > 0:
        repeat_count = 2
        state.echo_form_uses -= 1
        _trigger(state, Trigger.ATTACK_REPLAY_USED)
    skill_replay = False
    if card.is_skill and _can_play_twice(card):
        if state.skill_replays > 0:
            skill_replay = True
            _resolve(state, Effect(EffectType.CLEAR_SKILL_REPLAY, 1, Target.SELF))
            _trigger(state, Trigger.SKILL_REPLAY_USED)
        elif state.echo_form_uses > 0:
            skill_replay = True
            state.echo_form_uses -= 1
            _trigger(state, Trigger.SKILL_REPLAY_USED)
    defer_attack_replays = (card.is_attack and repeat_count > 1
                            and len(state.living_enemy_indices()) > 1
                            and _card_effects_need_enemy_choice(card.effects))
    for replay_index in range(1 if defer_attack_replays else repeat_count):
        if state.terminal:
            break
        play_action = (_forced_replay_target(state, action)
                       if replay_index else action)
        with _target_enemy(state, play_action.enemy_index):
            remaining, card_play_id, hand_was_nonempty, snapshots, defeats = _play_card_effects(
                state, card, play_action,
                was_retained_last_turn=was_retained_last_turn,
                played_cost=cost)
        if (state.pending_scry_cards or state.pending_draw_count
                or state.pending_enemy_target_effects):
            state.pending_card_effect_continuation = CardEffectContinuation(
                card.key, action, remaining, repeat_count - replay_index - 1,
                was_retained_last_turn, cost, exhaust_due_to_power, skill_replay,
                card_play_id, current_enemy_index=play_action.enemy_index,
                defer_attack_replays=defer_attack_replays,
                hand_was_nonempty_before_effects=hand_was_nonempty,
                remaining_snapshots=snapshots,
                previous_defeated_targets=defeats)
            break
        if replay_index < repeat_count - 1 and not state.pending_enemy_target_effects:
            _flush_deferred_effects(state)
            remaining_replays = repeat_count - replay_index - 1
            if (not defer_attack_replays and not state.terminal
                    and _attack_replay_has_choice(state, card,
                                                  remaining_replays, play_action)):
                state.pending_attack_replay = PendingAttackReplay(
                    card.key, remaining_replays, action.x_energy,
                    was_retained_last_turn, cost, exhaust_due_to_power)
                break
    if (state.pending_scry_cards or state.pending_draw_count
            or state.pending_enemy_target_effects):
        return
    if state.pending_attack_replay is None:
        if defer_attack_replays and not state.terminal:
            state.pending_attack_replay = PendingAttackReplay(
                card.key, repeat_count - 1, action.x_energy,
                was_retained_last_turn, cost, exhaust_due_to_power)
        elif skill_replay and not state.terminal:
            state.pending_skill_replay = card.key
            state.pending_skill_x_energy = action.x_energy
            state.pending_skill_was_retained_last_turn = was_retained_last_turn
            state.pending_skill_exhaust_due_to_power = exhaust_due_to_power
        else:
            _place_played_card(state, card, exhaust_due_to_power=exhaust_due_to_power)
    state.current_play_miracles = None


def _lock_die_roll(state: GameState) -> None:
    state.die_roll_locked = True
    if state.enemy_roll != state.initial_die_roll:
        modifier_index = _committed_die_adjustment_index(state)
        if modifier_index is not None:
            state.relic_uses[modifier_index] += 1
        else:
            potion_index = next((index for index, potion in enumerate(state.potions)
                                 if any(effect.type == EffectType.SELECT_DIE_ROLL
                                        for effect in potion.effects)), None)
            if potion_index is not None:
                state.potions.pop(potion_index)
    _trigger(state, Trigger.DIE_LOCK)
    if state.pending_enemy_target_effects:
        state.pending_die_lock_after_enemy_choice = True
    else:
        _finish_die_lock(state)


def _scry_autoplay_actions(state: GameState, card: CardDefinition) -> tuple[Action, ...]:
    living = state.living_enemy_indices()
    default_enemy = living[0] if len(living) == 1 else state.active_enemy_index
    queued = _queued_card_actions(state, card, len(state.hand), default_enemy=default_enemy)
    if any(action.orb_index is not None or action.hand_indices
           or action.discard_index is not None or action.discard_indices for action in queued):
        return queued
    if len(living) > 1 and (_card_effects_need_enemy_choice(card.effects)
                           or any(effect.target == Target.OTHER_ENEMY for effect in card.effects)):
        return tuple(ChooseEnemyTarget(index, other)
                     for index in living
                     for other in _other_enemy_choices(state, card.effects, index))
    return ()


def _play_scry_autoplay(state: GameState, boosted: CardDefinition, action: PlayCard) -> bool:
    with _target_enemy(state, action.enemy_index):
        effects, play_id, had_hand, snapshots, defeats = _play_card_effects(
            state, boosted, action, played_cost=0)
    if state.pending_enemy_target_effects or state.pending_scry_cards or state.pending_draw_count:
        state.pending_card_effect_continuation = CardEffectContinuation(
            boosted.key, action, effects, 0, False, 0, False, False, play_id,
            current_enemy_index=action.enemy_index,
            hand_was_nonempty_before_effects=had_hand,
            remaining_snapshots=snapshots, previous_defeated_targets=defeats,
            scry_autoplay_card=boosted,
            scry_parent=state.pending_card_effect_continuation,
            scry_discards_after=state.pending_scry_discards)
        state.pending_scry_discards = ()
        return False
    _place_played_card(state, state.cards[boosted.key])
    return True


def _resolve_scry_discards(state: GameState) -> None:
    while (state.pending_scry_discards and not state.pending_enemy_target_effects
           and not state.pending_scry_cards and not state.pending_draw_count):
        key, *remaining = state.pending_scry_discards
        state.pending_scry_discards = tuple(remaining)
        card = state.cards[key]
        autoplay = False
        for effect in card.on_scry_discard_effects:
            if effect.type == EffectType.PLAY_SCRIED_CARD:
                if state.terminal or not _queued_card_playable(state, card):
                    continue
                autoplay = True
                living = state.living_enemy_indices()
                boosted = replace(card, effects=tuple(
                    replace(card_effect, amount=card_effect.amount + effect.amount)
                    if card_effect.type == EffectType.DEAL_DAMAGE else card_effect
                    for card_effect in card.effects))
                if _scry_autoplay_actions(state, boosted):
                    state.pending_scry_autoplay = boosted
                    return
                enemy_index = living[0] if len(living) == 1 else state.active_enemy_index
                if not _play_scry_autoplay(state, boosted,
                                           PlayCard(0, x_energy=0, enemy_index=enemy_index)):
                    return
            else:
                _resolve(state, effect, card=card)
        if not autoplay:
            state.discard_pile.append(key)


def _resume_scry_autoplay(state: GameState) -> None:
    while (not state.pending_enemy_target_effects and not state.pending_scry_cards
           and state.pending_scry_autoplay is None
           and not state.pending_draw_count and state.player_hp > 0):
        continuation = state.pending_card_effect_continuation
        if state.pending_scry_discards:
            if continuation is None or not state.cards[continuation.card_key].is_attack:
                _finish_pending_attack_status(state)
            _finish_pending_card_play_triggers(state)
            _resolve_scry_discards(state)
        elif continuation is not None and continuation.scry_autoplay_card is not None:
            _resume_card_effect_continuation(state)
        else:
            return


def _continue_scry_resolution(state: GameState) -> None:
    _resume_scry_autoplay(state)
    if (state.pending_enemy_target_effects or state.pending_scry_cards
            or state.pending_scry_autoplay is not None or state.pending_draw_count):
        return
    _resume_card_effect_continuation(state)
    if state.pending_turn_start_after_scry and not state.pending_scry_cards:
        state.pending_turn_start_after_scry = False
        _complete_start_turn(state)


def step(state: GameState, action: Action) -> GameState:
    if action not in legal_actions(state):
        raise IllegalAction(f"illegal action: {action}")
    result = state.clone()
    resumes_card = (result.pending_card_effect_continuation is not None
                    and (isinstance(action, (ChooseEnemyTarget, ChooseScryDiscards))
                         or (isinstance(action, PlayQueuedCard)
                             and result.pending_scry_autoplay is not None)))
    if not resumes_card:
        result.last_hand_exhaust_count = 0
        result.last_hand_discard_count = 0
    if (isinstance(action, (ChooseEnemyTarget, PlayQueuedCard))
            and not result.pending_enemy_target_effects
            and result.pending_scry_autoplay is not None):
        boosted = result.pending_scry_autoplay
        result.pending_scry_autoplay = None
        if isinstance(action, PlayQueuedCard):
            chosen = PlayCard(0, action.orb_index, 0, action.hand_indices,
                              action.discard_index, action.discard_indices,
                              action.enemy_index, action.other_enemy_index)
        else:
            chosen = PlayCard(0, x_energy=0, enemy_index=action.enemy_index,
                              other_enemy_index=action.other_enemy_index)
        _play_scry_autoplay(result, boosted, chosen)
        _continue_scry_resolution(result)
    elif isinstance(action, ChooseEnemyTarget):
        pending = result.pending_enemy_target_effects.pop(0)
        defeated_targets: set[int] = set()
        previous_play_cost = result.current_play_cost
        previous_card_play_id = result.current_card_play_id
        result.current_card_play_id = pending.card_play_id
        if pending.played_cost is not None:
            result.current_play_cost = pending.played_cost
        with _target_enemy(result, action.enemy_index):
            if pending.effect.type == EffectType.THROW_ALL_SHIVS:
                assert pending.effect.card is not None
                if result.shivs:
                    _use_shiv(result, pending.effect.card,
                              bonus_damage=pending.effect.amount)
            else:
                if (pending.attack and pending.effect.type in
                        (EffectType.DEAL_DAMAGE, EffectType.DEAL_DAMAGE_PER_ORB)):
                    target_indices = (
                        tuple(index for index in result.living_enemy_indices()
                              if index == result.boss_enemy_index
                              or (result.enemy_row if index == result.active_enemy_index
                                  else result.enemy_members[index].row) == result.enemy_row)
                        if pending.effect.target == Target.CHOSEN_ENEMY_ROW
                        else (action.enemy_index,))
                    for index in target_indices:
                        with _target_enemy(result, index):
                            if result.enemy_vulnerable > 0:
                                result.pending_attack_vulnerable_targets.add(index)
                target = (Target.ENEMY_ROW
                          if pending.effect.target == Target.CHOSEN_ENEMY_ROW
                          else Target.ENEMY)
                _resolve(
                         result, replace(pending.effect, target=target),
                         attack=pending.attack, card=pending.card,
                         card_effect=pending.card_effect,
                         was_retained_last_turn=pending.was_retained_last_turn,
                         x_energy=pending.x_energy,
                         snapshot_amount=pending.snapshot_amount,
                         defeated_targets=defeated_targets)
        continuation = result.pending_card_effect_continuation
        if (pending.card_effect and continuation is not None
                and continuation.card_play_id == pending.card_play_id):
            if pending.effect.target == Target.CHOSEN_ENEMY_ROW:
                continuation = replace(continuation, chosen_row_index=action.enemy_index)
            if defeated_targets:
                continuation = replace(
                    continuation, previous_defeated_targets=(
                        continuation.previous_defeated_targets.union(defeated_targets)))
            result.pending_card_effect_continuation = continuation
        result.current_play_cost = previous_play_cost
        result.current_card_play_id = previous_card_play_id
        if (not result.pending_enemy_target_effects
                and result.pending_draw_count and not result.terminal):
            count = result.pending_draw_count
            result.pending_draw_count = 0
            drawn = _draw(result, count)
            if result.pending_draw_result_continuation is not None:
                result.pending_draw_result_continuation = replace(
                    result.pending_draw_result_continuation,
                    drawn=result.pending_draw_result_continuation.drawn + drawn)
        if (not result.pending_enemy_target_effects
                and not result.pending_draw_count
                and result.pending_draw_result_continuation is not None
                and not result.terminal):
            continuation = result.pending_draw_result_continuation
            result.pending_draw_result_continuation = None
            _finish_draw_result(result, continuation)
        if (not result.pending_enemy_target_effects
                and not result.pending_draw_count
                and result.pending_draw_discard_after_draw
                and not result.terminal):
            result.pending_draw_discard_after_draw = False
            if result.hand:
                result.pending_discard_count = 1
            else:
                _advance_draw_discard_choices(result)
        if (result.pending_start_turn_draw and not result.pending_draw_count
                and not result.pending_enemy_target_effects
                and not result.terminal):
            result.pending_start_turn_draw = False
            _trigger(result, Trigger.TURN_START_AFTER_DRAW)
            if result.pending_enemy_target_effects:
                result.pending_turn_start_after_enemy_choice = True
            else:
                _finish_start_turn_after_draw(result)
        _resume_scry_autoplay(result)
        if result.pending_card_effect_continuation is not None:
            _finish_pending_card_play_triggers(result)
        card_continuation = result.pending_card_effect_continuation
        if (not result.pending_enemy_target_effects
                and not result.pending_draw_count
                and not result.pending_scry_cards
                and result.pending_scry_autoplay is None
                and card_continuation is not None
                and (not result.terminal or result.winner == "player")):
            _resume_card_effect_continuation(result)
        if (not result.pending_enemy_target_effects
                and not result.pending_draw_count
                and result.pending_effect_sequence_continuation is not None
                and not result.terminal):
            _resolve_effect_sequence(result,
                                     result.pending_effect_sequence_continuation)
        if result.pending_card_effect_continuation is None:
            _finish_pending_attack_status(result)
        _finish_pending_card_play_triggers(result)
        if (result.pending_turn_start_after_scry and not result.pending_scry_cards
                and result.pending_scry_autoplay is None
                and not result.pending_scry_discards and not result.pending_enemy_target_effects):
            result.pending_turn_start_after_scry = False
            _complete_start_turn(result)
        if (not result.pending_enemy_target_effects
                and result.pending_die_lock_after_enemy_choice
                and not result.terminal):
            result.pending_die_lock_after_enemy_choice = False
            _finish_die_lock(result)
        if (not result.pending_enemy_target_effects
                and result.pending_end_turn_after_enemy_choice
                and not result.terminal):
            result.pending_end_turn_after_enemy_choice = False
            if (result.pending_autoplay_cards or result.autoplay_queue
                    or result.autoplay_chain_remaining):
                result.pending_end_turn_after_autoplay = True
            else:
                choices = result.pending_end_turn_orb_choices
                result.pending_end_turn_orb_choices = ()
                cards_first = result.pending_end_turn_cards_before_metallicize
                result.pending_end_turn_cards_before_metallicize = False
                _resolve_end_turn_events(result, choices, cards_first)
        if (not result.pending_enemy_target_effects
                and result.pending_end_turn_orb_continuation is not None
                and not result.terminal):
            continuation = result.pending_end_turn_orb_continuation
            result.pending_end_turn_orb_continuation = None
            _continue_end_turn_orb_passives(
                result, continuation.remaining_orbs,
                continuation.cards_before_metallicize)
        if (not result.pending_enemy_target_effects
                and result.pending_end_turn_hand_effects_after_enemy_choice
                and not result.terminal):
            result.pending_end_turn_hand_effects_after_enemy_choice = False
            cards_first = result.pending_end_turn_metallicize_after_cards
            result.pending_end_turn_metallicize_after_cards = False
            _continue_end_turn_hand_effects(result, cards_first)
        if (not result.pending_enemy_target_effects
                and result.pending_finish_end_turn_after_enemy_choice
                and not result.terminal):
            result.pending_finish_end_turn_after_enemy_choice = False
            _finish_end_turn_after_effects(result)
        if (not result.pending_enemy_target_effects
                and result.pending_end_turn_enemy_phase_after_enemy_choice
                and not result.terminal):
            result.pending_end_turn_enemy_phase_after_enemy_choice = False
            _finish_end_turn_enemy_phase(result)
        if (not result.pending_enemy_target_effects
                and result.pending_turn_start_after_enemy_choice
                and not result.terminal):
            result.pending_turn_start_after_enemy_choice = False
            _finish_start_turn_after_draw(result)
    elif isinstance(action, UseShiv):
        from .content.board_game.cards.shiv_surrogate import CARD as SHIV
        with _target_enemy(result, action.enemy_index):
            _use_shiv(result, SHIV)
    elif isinstance(action, UseMiracle):
        result.miracles -= 1
        _gain_energy(result, 1)
    elif isinstance(action, DiscardExcessShiv):
        result.shivs -= 1
    elif isinstance(action, DiscardCard):
        _discard_chosen_hand(result, (action.hand_index,))
    elif isinstance(action, DiscardCards):
        _discard_chosen_hand(result, action.hand_indices)
    elif isinstance(action, PutHandCardOnDrawTop):
        result.draw_pile.append(_pop_hand(result, action.hand_index))
        result.pending_hand_to_draw_top -= 1
    elif isinstance(action, ChooseDrawPileCards):
        selected = tuple(result.draw_pile[index] for index in action.draw_indices)
        for index in reversed(action.draw_indices):
            result.draw_pile.pop(index)
        result.hand.extend(selected)
        result.pending_draw_search_count = 0
        if result.pending_draw_shuffle:
            result.pending_draw_shuffle = False
            _shuffle_draw_pile(result)
    elif isinstance(action, ChooseDrawPileCardToPlayTwice):
        key = result.draw_pile.pop(action.draw_index)
        copy_key = f"{key}#queued-copy"
        while copy_key in result.cards:
            copy_key += "#"
        result.cards[copy_key] = replace(result.cards[key], key=copy_key)
        result.purged_queued_cards.add(copy_key)
        result.autoplay_queue = (copy_key, key) + result.autoplay_queue
        result.autoplay_exhaust_queue = (False, True) + result.autoplay_exhaust_queue
        result.pending_draw_double_play = False
        if result.pending_draw_shuffle:
            result.pending_draw_shuffle = False
            _shuffle_draw_pile(result)
    elif isinstance(action, ChooseScryDiscards):
        discarded = tuple(result.pending_scry_cards[index]
                          for index in action.revealed_indices)
        original_draw_count = len(result.draw_pile)
        for index in action.revealed_indices:
            result.draw_pile.pop(original_draw_count - 1 - index)
        result.pending_scry_cards = ()
        result.pending_scry_discards = discarded + result.pending_scry_discards
        _continue_scry_resolution(result)
    elif isinstance(action, ChooseAutoplayOrder):
        index, = action.drawn_indices
        selected = result.pending_autoplay_cards[index]
        exhaust = result.pending_autoplay_exhaust
        result.pending_autoplay_cards = (result.pending_autoplay_cards[:index]
                                         + result.pending_autoplay_cards[index + 1:])
        if not result.pending_autoplay_cards:
            result.pending_autoplay_exhaust = False
        result.autoplay_card_selected = True
        result.autoplay_queue = (selected,) + result.autoplay_queue
        result.autoplay_exhaust_queue = (exhaust,) + result.autoplay_exhaust_queue
    elif isinstance(action, ChooseExhaustCard):
        result.hand.append(result.exhaust_pile.pop(action.exhaust_index))
        result.pending_exhaust_choice = False
    elif isinstance(action, ChooseCardOption):
        option = result.pending_card_options[action.option_index]
        target_index = result.pending_card_options_enemy_index
        result.pending_card_options = ()
        result.pending_card_options_enemy_index = 0
        with _target_enemy(result, target_index):
            for effect in option.effects:
                _resolve(result, effect,
                         attack=(option.option_damage_uses_attack_modifiers
                                 and effect.type == EffectType.DEAL_DAMAGE),
                         card_effect=True, card=option)
        result.pending_card_options_autoplay = False
    elif isinstance(action, LockDieRoll):
        _lock_die_roll(result)
    elif isinstance(action, SelectDieRoll):
        _set_enemy_move_for_roll(result, action.roll)
    elif isinstance(action, CopyDieAbility):
        relic = result.relics[action.relic_index]
        used_two = bool(result.die_copy_two and relic.die_two_compatible)
        if used_two:
            _trigger(result, Trigger.DIE_COPY_TWO_USED)
            _resolve(result, Effect(EffectType.CLEAR_DIE_COPY_TWO, 0, Target.SELF))
        else:
            _trigger(result, Trigger.DIE_COPY_USED)
            _resolve(result, Effect(EffectType.CLEAR_DIE_COPY_ANY, 0, Target.SELF))
        for effect in (relic.die_two_ability_effects
                       if used_two and relic.die_two_ability_effects else
                       relic.die_ability_options[action.option_index]
                       if relic.die_ability_options else relic.die_ability_effects):
            _resolve(result, effect, chosen_hand_indices=action.hand_indices)
    elif isinstance(action, DeclineDieCopy):
        _trigger(result, Trigger.DIE_COPY_DECLINED)
        _resolve(result, Effect(EffectType.CLEAR_DIE_COPY_ANY, 0, Target.SELF))
    elif isinstance(action, DeclineTwoDieCopy):
        _trigger(result, Trigger.DIE_COPY_TWO_DECLINED)
        _resolve(result, Effect(EffectType.CLEAR_DIE_COPY_TWO, 0, Target.SELF))
    elif isinstance(action, PlayCard):
        pending_two_copy = bool(result.die_copy_two)
        pending_any_copy = bool(result.die_copy_any)
        if pending_two_copy:
            _trigger(result, Trigger.DIE_COPY_TWO_DECLINED)
            _resolve(result, Effect(EffectType.CLEAR_DIE_COPY_TWO, 0, Target.SELF))
        if pending_any_copy:
            _trigger(result, Trigger.DIE_COPY_DECLINED)
            _resolve(result, Effect(EffectType.CLEAR_DIE_COPY_ANY, 0, Target.SELF))
        _expire_manual_play_powers(result)
        result.current_play_miracles = result.miracles
        was_retained_last_turn = action.hand_index in result.retained_hand_indices
        was_free = action.hand_index in result.free_hand_indices
        key = _pop_hand(result, action.hand_index)
        card = result.cards[key]
        exhaust_due_to_power = (card.is_skill and
                                _active_power_has(result, "exhaust_skills_on_play"))
        free_power_keys = _free_power_keys(result, card)
        next_card_requirement = _next_card_energy_requirement(result)
        cost = (0 if was_free or free_power_keys or
                (card.is_skill and _active_power_has(result, "free_skills"))
                else next_card_requirement if next_card_requirement is not None
                else _effective_card_cost(result, card,
                                          retained_last_turn=was_retained_last_turn))
        _consume_free_powers(result, free_power_keys)
        _spend_card_energy(result, action.x_energy if cost == -1 else cost)
        with _target_enemy(result, action.enemy_index):
            _resolve_played_card(result, card, action, cost=cost,
                                 was_retained_last_turn=was_retained_last_turn,
                                 exhaust_due_to_power=exhaust_due_to_power)
    elif isinstance(action, ReplayCard):
        if result.pending_attack_replay is not None:
            replay = result.pending_attack_replay
            result.pending_attack_replay = None
            card = result.cards[replay.card_key]
            with _target_enemy(result, action.enemy_index):
                remaining, card_play_id, hand_was_nonempty, snapshots, defeats = _play_card_effects(
                    result, card, action,
                    was_retained_last_turn=replay.was_retained_last_turn,
                    played_cost=replay.played_cost)
            if (result.pending_scry_cards or result.pending_draw_count
                    or result.pending_enemy_target_effects):
                result.pending_card_effect_continuation = CardEffectContinuation(
                    replay.card_key, action, remaining, replay.remaining - 1,
                    replay.was_retained_last_turn, replay.played_cost,
                    replay.exhaust_due_to_power, False, card_play_id,
                    current_enemy_index=action.enemy_index,
                    defer_attack_replays=True,
                    hand_was_nonempty_before_effects=hand_was_nonempty,
                    remaining_snapshots=snapshots,
                    previous_defeated_targets=defeats)
            elif replay.remaining > 1 and not result.terminal:
                _flush_deferred_effects(result)
                if not result.terminal:
                    result.pending_attack_replay = replace(
                        replay, remaining=replay.remaining - 1)
                else:
                    _place_played_card(result, card,
                                       exhaust_due_to_power=replay.exhaust_due_to_power)
            else:
                _place_played_card(result, card,
                                   exhaust_due_to_power=replay.exhaust_due_to_power)
        else:
            assert result.pending_skill_replay is not None
            key = result.pending_skill_replay
            was_retained_last_turn = result.pending_skill_was_retained_last_turn
            previously_exhausting = result.pending_skill_exhaust_due_to_power
            result.pending_skill_replay = None
            result.pending_skill_x_energy = None
            result.pending_skill_was_retained_last_turn = False
            result.pending_skill_exhaust_due_to_power = False
            card = result.cards[key]
            exhaust_due_to_power = (previously_exhausting or
                                    (card.is_skill and
                                     _active_power_has(result, "exhaust_skills_on_play")))
            with _target_enemy(result, action.enemy_index):
                remaining, card_play_id, hand_was_nonempty, snapshots, defeats = _play_card_effects(
                    result, card, action,
                    was_retained_last_turn=was_retained_last_turn)
            if (result.pending_scry_cards or result.pending_draw_count
                    or result.pending_enemy_target_effects):
                result.pending_card_effect_continuation = CardEffectContinuation(
                    key, action, remaining, 0, was_retained_last_turn, None,
                    exhaust_due_to_power, False, card_play_id,
                    current_enemy_index=action.enemy_index,
                    hand_was_nonempty_before_effects=hand_was_nonempty,
                    remaining_snapshots=snapshots,
                    previous_defeated_targets=defeats)
            else:
                _place_played_card(result, card,
                                   exhaust_due_to_power=exhaust_due_to_power)
    elif isinstance(action, PlayQueuedCard):
        result.autoplay_card_selected = False
        key = result.autoplay_queue[0]
        result.autoplay_queue = result.autoplay_queue[1:]
        exhaust_after_play = result.autoplay_exhaust_queue[0]
        result.autoplay_exhaust_queue = result.autoplay_exhaust_queue[1:]
        card = result.cards[key]
        playable = _queued_card_playable(result, card)
        if key in result.hand:
            index = len(result.hand) - 1 - result.hand[::-1].index(key)
            _pop_hand(result, index)
            in_discard = False
        elif key in result.discard_pile:
            in_discard = True
            if playable:
                result.discard_pile.pop(len(result.discard_pile) - 1 -
                                        result.discard_pile[::-1].index(key))
        elif key in result.draw_pile:
            result.draw_pile.pop(len(result.draw_pile) - 1 -
                                 result.draw_pile[::-1].index(key))
            in_discard = False
        else:
            in_discard = False
        if playable:
            result.current_play_miracles = result.miracles
            exhaust_due_to_power = (exhaust_after_play or
                                    (card.is_skill and
                                     _active_power_has(result, "exhaust_skills_on_play")))
            _consume_free_powers(result, _free_power_keys(result, card))
            queued_action = PlayCard(0, action.orb_index, 0, action.hand_indices,
                                     action.discard_index, action.discard_indices,
                                     action.enemy_index, action.other_enemy_index)
            result.resolving_autoplay_card = True
            with _target_enemy(result, action.enemy_index):
                _resolve_played_card(result, card, queued_action, cost=0,
                                     exhaust_due_to_power=exhaust_due_to_power)
            if result.pending_card_options:
                result.pending_card_options_autoplay = True
            if result.pending_card_effect_continuation is None:
                result.resolving_autoplay_card = False
        elif key in result.purged_queued_cards:
            result.purged_queued_cards.remove(key)
            result.cards.pop(key)
        elif not in_discard:
            result.discard_pile.append(key)
        if (not result.pending_autoplay_cards and result.autoplay_pool_stack
                and len(result.autoplay_queue) == result.autoplay_pool_stack[-1][2]):
            (result.pending_autoplay_cards, result.pending_autoplay_exhaust,
             _) = result.autoplay_pool_stack[-1]
            result.autoplay_pool_stack = result.autoplay_pool_stack[:-1]
    elif isinstance(action, ContinueAutoplay):
        result.autoplay_chain_remaining -= 1
        _resolve(result, Effect(EffectType.DRAW_AND_QUEUE_PLAY, 1, Target.SELF))
    elif isinstance(action, ResolvePendingEndTurn):
        result.pending_end_turn_after_autoplay = False
        choices = result.pending_end_turn_orb_choices
        result.pending_end_turn_orb_choices = ()
        cards_first = result.pending_end_turn_cards_before_metallicize
        result.pending_end_turn_cards_before_metallicize = False
        _resolve_end_turn_events(result, choices, cards_first)
    elif isinstance(action, ChooseEndTurnHandOrder):
        result.pending_end_turn_hand_order = False
        metallicize_after_cards = result.pending_end_turn_metallicize_after_cards
        result.pending_end_turn_metallicize_after_cards = False
        _finish_end_turn_hand_effects(result, action.hand_indices,
                                      metallicize_after_cards)
    elif isinstance(action, UsePotion):
        had_full_inventory = len(result.potions) >= result.potion_capacity
        potion = result.potions.pop(action.potion_index)
        _resolve_effect_sequence(result, EffectSequenceContinuation(
            potion.effects, action.enemy_index, action.hand_indices,
            action.discard_index, action.discard_indices, had_full_inventory))
    elif isinstance(action, DiscardPotion):
        result.potions.pop(action.potion_index)
    elif isinstance(action, ClaimPendingPotion):
        result.potions.append(result.pending_potions.pop(action.pending_index))
    elif isinstance(action, DiscardPendingPotion):
        result.pending_potions.pop(action.pending_index)
    elif isinstance(action, ChooseCourierDeck):
        from .potion_deck import draw_potion_key, potion_from_draw_key
        from .relic_deck import draw_relic_key, remove_relic_copy
        from .shop_prices import POTION_PRICES, RELIC_PRICES
        result.pending_courier_deck_choice = False
        if action.kind == "potion":
            key, result.potion_deck = draw_potion_key(result.potion_deck)
            potion = potion_from_draw_key(result.potion_catalog, key)
            result.pending_purchase_offer = PurchaseOffer("potion", potion.key,
                                                          POTION_PRICES[potion.key])
        else:
            key, result.relic_deck = draw_relic_key(result.relic_deck)
            if result.relic_catalog[key].redraw_when_offered_for_purchase:
                result.relic_deck = remove_relic_copy(result.relic_deck, key)
                key, result.relic_deck = draw_relic_key(result.relic_deck)
            if key not in RELIC_PRICES:
                raise NotImplementedError(f"relic has no Courier price: {key}")
            result.pending_purchase_offer = PurchaseOffer("relic", key,
                                                          RELIC_PRICES[key])
    elif isinstance(action, BuyPurchaseOffer):
        offer = result.pending_purchase_offer
        assert offer is not None
        result.pending_purchase_offer = None
        result.player_gold -= offer.price
        if offer.kind == "potion":
            potion = result.potion_catalog[offer.key]
            if len(result.potions) < result.potion_capacity:
                result.potions.append(potion)
            else:
                result.pending_potions.append(potion)
        else:
            relic = result.relic_catalog[offer.key]
            if relic.key in result.relic_deck:
                from .relic_deck import remove_relic_copy
                result.relic_deck = remove_relic_copy(result.relic_deck,
                                                       relic.key)
            result.relics += (relic,)
            result.relic_uses.append(0)
            result.relic_uses_this_turn.append(0)
            result.purchased_relics += (relic,)
            for effect in relic.passive_effects:
                if effect.type not in (EffectType.IGNORE_MAP_PATHS,
                                       EffectType.TELEPORT_TO_HIGHER_MAP_ROOM):
                    _resolve(result, effect)
            for triggered in relic.triggered_effects:
                if triggered.trigger == Trigger.EQUIP:
                    if triggered.probability != 1.0:
                        raise NotImplementedError("probabilistic combat relic acquisition")
                    for effect in triggered.effects:
                        _resolve(result, effect)
    elif isinstance(action, DiscardPurchaseOffer):
        result.pending_purchase_offer = None
    elif isinstance(action, UseRelic):
        relic = result.relics[action.relic_index]
        if relic.active_window_power is not None:
            result.power_stacks.pop(relic.active_window_power.key, None)
            result.player_power_definitions.pop(relic.active_window_power.key, None)
        if relic.active_effects[0].type not in (EffectType.ADJUST_DIE_UP,
                                                EffectType.ADJUST_DIE_DOWN):
            if relic.active_uses_per_combat:
                result.relic_uses[action.relic_index] += 1
            if relic.active_uses_per_turn:
                result.relic_uses_this_turn[action.relic_index] += 1
        _resolve_effect_sequence(result, EffectSequenceContinuation(
            relic.active_effects, result.active_enemy_index,
            action.hand_indices, action.discard_index, action.discard_indices,
            False))
    elif isinstance(action, UsePower):
        _activate_power(result, action.power_key)
    elif isinstance(action, ChooseRetainCards):
        result.pending_retain_choice = False
        _finish_end_turn(result, action.hand_indices)
    elif isinstance(action, EndTurn):
        for key, power in tuple(result.player_power_definitions.items()):
            if (result.enemy_hp > 0 and result.power_stacks.get(key, 0) > 0
                    and power.auto_activate_at_end_turn
                    and result.power_uses_this_turn.get(key, 0) < power.active_uses_per_turn):
                _activate_power(result, key)
        if result.pending_enemy_target_effects:
            result.pending_end_turn_after_enemy_choice = True
            result.pending_end_turn_orb_choices = action.orb_choices
            result.pending_end_turn_cards_before_metallicize = action.cards_before_metallicize
        elif (result.pending_autoplay_cards or result.autoplay_queue
                or result.autoplay_chain_remaining):
            result.pending_end_turn_after_autoplay = True
            result.pending_end_turn_orb_choices = action.orb_choices
            result.pending_end_turn_cards_before_metallicize = action.cards_before_metallicize
        else:
            _resolve_end_turn_events(result, action.orb_choices,
                                     action.cards_before_metallicize)
    _flush_deferred_effects(result)
    if state.winner is None and result.winner == "player" and result.player_hp > 0:
        _trigger(result, Trigger.PRE_VICTORY)
        _trigger(result, Trigger.VICTORY)
        result.shivs = 0
    if not result.terminal:
        _refresh_enemy_attack_intents(result)
    return result
