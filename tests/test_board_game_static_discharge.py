from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, STATIC_DISCHARGE
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING
from spire_rl.game.content.board_game.powers import STATIC_DISCHARGE as STATIC_POWER


def test_static_discharge_and_upgrade_boost_lightning_only():
    assert CARDS["BGStaticDischarge"] is STATIC_DISCHARGE
    assert CARDS["BGStaticDischarge+"] is STATIC_DISCHARGE.upgrade
    for card, stacks in ((STATIC_DISCHARGE, 1), (STATIC_DISCHARGE.upgrade, 2)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=2)
        state.orbs = [LIGHTNING, FROST]
        played = step(state, PlayCard(0))
        assert played.power_stacks == {STATIC_POWER.key: stacks}
        assert played.orb_type_passive_bonuses == {LIGHTNING.key: stacks}
        assert played.active_powers == [card.key]
        after = step(played, EndTurn())
        assert after.enemy_hp == state.enemy_hp - 1 - stacks
        assert after.player_hp == state.player_hp - 1


def test_static_discharge_card_encodes_target_orb_and_stack_count():
    base = mechanic_tokens(STATIC_DISCHARGE)
    upgraded = mechanic_tokens(STATIC_DISCHARGE.upgrade)
    assert any(token.effect_type == EffectType.GAIN_ORB_TYPE_PASSIVE_BONUS for token in base)
    assert any(token.entity_type == 5 for token in base)
    assert base != upgraded


def test_upgraded_static_discharge_costs_two_and_boosts_chosen_lightning_hit():
    enemies = (EnemyDefinition("first", 5, 0), EnemyDefinition("second", 5, 0))
    card = STATIC_DISCHARGE.upgrade
    state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                     enemies=enemies, enemy_attack=0)
    state.orbs = [LIGHTNING, FROST]

    played = step(state, PlayCard(0))
    assert played.energy == state.energy - 2
    assert played.power_stacks[STATIC_POWER.key] == 2
    pending = step(played, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    chosen = step(pending, ChooseEnemyTarget(0))
    assert [enemy.hp for enemy in chosen.enemy_members] == [2, 5]
