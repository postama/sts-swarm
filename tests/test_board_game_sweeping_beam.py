from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, SWEEPING_BEAM
from spire_rl.game.definitions import Resource, Target


def test_sweeping_beam_deals_area_damage_and_draws_one():
    state = new_game(deck=(SWEEPING_BEAM.key,) * 2, cards=CARDS, hand_size=1)
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    result = step(pending, ChooseEnemyTarget(0))
    assert (result.enemy_hp, result.energy, len(result.hand)) == (29, 2, 1)
    assert SWEEPING_BEAM.effects[0].target == Target.CHOSEN_ENEMY_ROW


def test_upgraded_sweeping_beam_deals_two_and_draws_one():
    upgraded = SWEEPING_BEAM.upgraded()
    state = new_game(deck=(upgraded.key,) * 2, cards=CARDS, hand_size=1)
    result = step(step(state, PlayCard(0)), ChooseEnemyTarget(0))
    assert (result.enemy_hp, len(result.hand)) == (28, 1)


def test_sweeping_beam_hits_chosen_row_and_boss_then_draws_and_encodes_both_effects():
    for card, damage in ((SWEEPING_BEAM, 1), (SWEEPING_BEAM.upgraded(), 2)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 8, 0), EnemyDefinition("second", 8, 0),
            EnemyDefinition("third", 8, 0), EnemyDefinition("boss", 8, 0)),
            enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
        state.hand = [card.key]
        state.draw_pile = ["BGStrike_W"]
        pending = step(state, PlayCard(0))
        assert pending.hand == []
        assert legal_actions(pending) == (
            ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
        result = step(pending, ChooseEnemyTarget(1))
        assert [enemy.hp for enemy in result.enemy_members] == [
            8, 8 - damage, 8 - damage, 8 - damage]
        assert result.hand == ["BGStrike_W"]
        effects = [t for t in mechanic_tokens(card) if t.kind == 5]
        assert [t.effect_type for t in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.DRAW_CARDS]
        assert effects[0].target == Target.CHOSEN_ENEMY_ROW
        assert effects[0].amount == log1p(damage)
        assert effects[1].resource == Resource.DRAW_PILE_CARDS
