import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseEnemyTarget, ChooseScryDiscards,
                           Effect, EffectType, EnemyDefinition, OrbDefinition, PlayCard,
                           PlayQueuedCard, RelicDefinition, Target, Trigger, legal_actions,
                           new_game, step)


SCRY = CardDefinition("scry_source", 0, (Effect(EffectType.SCRY, 2, Target.SELF),))
AUTO = CardDefinition(
    "scry_attack", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
    on_scry_discard_effects=(Effect(EffectType.PLAY_SCRIED_CARD, 5, Target.ENEMY),))
PLAIN = CardDefinition("plain_attack", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))


def test_scry_discard_autoplays_only_selected_copy_with_attack_rules():
    state = new_game(deck=(), cards={card.key: card for card in (SCRY, AUTO, PLAIN)},
                     enemy_hp=20, enemy_attack=0)
    state.hand = [SCRY.key]
    state.draw_pile = [PLAIN.key, AUTO.key]
    state.player_strength = 1
    pending = step(state, PlayCard(0))
    assert pending.pending_scry_cards == (AUTO.key, PLAIN.key)
    played = step(pending, ChooseScryDiscards((0,)))
    assert played.enemy_hp == 13
    assert played.attacks_played_this_turn == 1
    assert played.cards_played_this_turn == 2
    assert played.energy == pending.energy
    assert played.draw_pile == [PLAIN.key]
    assert played.discard_pile.count(AUTO.key) == 1


def test_scry_autoplay_hook_exposes_trigger_and_bonus_to_encoder():
    tokens = mechanic_tokens(AUTO)
    assert any(token.trigger == Trigger.SCRY_DISCARD for token in tokens)
    assert any(token.effect_type == EffectType.PLAY_SCRIED_CARD
               and token.amount == math.log1p(5) for token in tokens)


def test_scry_autoplay_targets_the_only_survivor_after_the_first_enemy_dies():
    enemies = (EnemyDefinition("first", 1, 0), EnemyDefinition("survivor", 10, 0))
    state = new_game(deck=(), cards={card.key: card for card in (SCRY, AUTO, PLAIN)},
                     enemies=enemies)
    state.hand = [PLAIN.key, SCRY.key]
    state.draw_pile = [AUTO.key]
    defeated = step(state, PlayCard(0, enemy_index=0))
    assert defeated.active_enemy_index == 0
    pending = step(defeated, PlayCard(0))
    played = step(pending, ChooseScryDiscards((0,)))

    assert [enemy.hp for enemy in played.enemy_members] == [0, 4]
    assert not played.pending_enemy_target_effects
    assert played.discard_pile.count(AUTO.key) == 1


@pytest.mark.parametrize("exhaust", [False, True])
def test_scry_autoplay_enters_its_final_pile_after_its_targeted_hit(exhaust):
    attack = replace(AUTO, exhaust=exhaust)
    enemies = (EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0))
    state = new_game(deck=(), cards={SCRY.key: SCRY, attack.key: attack}, enemies=enemies)
    state.hand = [SCRY.key]
    state.draw_pile = [attack.key]

    pending = step(step(state, PlayCard(0)), ChooseScryDiscards((0,)))
    assert attack.key not in pending.discard_pile
    assert attack.key not in pending.exhaust_pile
    resolved = step(pending, ChooseEnemyTarget(1))
    assert resolved.enemy_members[1].hp == 4
    assert resolved.discard_pile == ([SCRY.key] if exhaust else [attack.key, SCRY.key])
    assert resolved.exhaust_pile == ([attack.key] if exhaust else [])


def test_scry_autoplay_uses_one_target_for_two_hits():
    attack = replace(AUTO, effects=AUTO.effects * 2)
    enemies = (EnemyDefinition("first", 20, 0), EnemyDefinition("second", 20, 0))
    state = new_game(deck=(), cards={SCRY.key: SCRY, attack.key: attack}, enemies=enemies)
    state.hand = [SCRY.key]
    state.draw_pile = [attack.key]
    state.enemy_members[1].block = 1

    pending = step(step(state, PlayCard(0)), ChooseScryDiscards((0,)))
    resolved = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in resolved.enemy_members] == [20, 9]
    assert not resolved.pending_enemy_target_effects
    assert resolved.discard_pile == [attack.key, SCRY.key]


@pytest.mark.parametrize("other,first_hp", [(None, 20), (0, 14)])
def test_scry_autoplay_offers_a_distinct_optional_second_target(other, first_hp):
    attack = replace(AUTO, effects=(*AUTO.effects,
                                   Effect(EffectType.DEAL_DAMAGE, 1, Target.OTHER_ENEMY)))
    enemies = (EnemyDefinition("first", 20, 0), EnemyDefinition("second", 20, 0))
    state = new_game(deck=(), cards={SCRY.key: SCRY, attack.key: attack}, enemies=enemies)
    state.hand = [SCRY.key]
    state.draw_pile = [attack.key]

    pending = step(step(state, PlayCard(0)), ChooseScryDiscards((0,)))
    assert ChooseEnemyTarget(1, other_enemy_index=1) not in legal_actions(pending)
    action = ChooseEnemyTarget(1, other_enemy_index=other)
    assert action in legal_actions(pending)
    resolved = step(pending, action)
    assert [enemy.hp for enemy in resolved.enemy_members] == [first_hp, 14]


def test_scry_autoplay_can_choose_a_card_to_retrieve_from_discard():
    card = CardDefinition("retrieve-automatically", 1, (
        Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_HAND, 1, Target.SELF),
    ), card_kind=CardKind.ATTACK, on_scry_discard_effects=AUTO.on_scry_discard_effects)
    state = new_game(deck=(), cards={c.key: c for c in (SCRY, card, PLAIN, AUTO)})
    state.hand = [SCRY.key]
    state.draw_pile = [card.key]
    state.discard_pile = [PLAIN.key, AUTO.key]

    pending = step(step(state, PlayCard(0)), ChooseScryDiscards((0,)))
    assert legal_actions(pending) == (PlayQueuedCard(discard_index=0),
                                      PlayQueuedCard(discard_index=1))
    resolved = step(pending, PlayQueuedCard(discard_index=1))
    assert resolved.hand == [AUTO.key]
    assert resolved.discard_pile == [PLAIN.key, card.key, SCRY.key]
    assert resolved.energy == state.energy


@pytest.mark.parametrize("bonus", [0, 2])
def test_scry_autoplay_orb_choice_uses_effective_x_at_zero_energy(bonus):
    card = CardDefinition("evoke-on-autoplay", -1, (
        Effect(EffectType.EVOKE_ORB, 0, Target.CHOSEN_ORB, x_amount_per_energy=1),
    ), card_kind=CardKind.ATTACK, on_scry_discard_effects=AUTO.on_scry_discard_effects)
    first = OrbDefinition("empty-orb", (), ())
    second = OrbDefinition("block-orb", (), (Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),))
    relics = (RelicDefinition("bonus-x", (), x_effect_bonus=bonus),) if bonus else ()
    state = new_game(deck=(), cards={SCRY.key: SCRY, card.key: card}, relics=relics)
    state.hand = [SCRY.key]
    state.draw_pile = [card.key]
    state.orbs = [first, second]

    result = step(step(state, PlayCard(0)), ChooseScryDiscards((0,)))
    if bonus:
        assert legal_actions(result) == (PlayQueuedCard(orb_index=0), PlayQueuedCard(orb_index=1))
        result = step(result, PlayQueuedCard(orb_index=1))
    assert result.orbs == ([first] if bonus else [first, second])
    assert result.block == 3 * bonus
    assert result.energy == state.energy
