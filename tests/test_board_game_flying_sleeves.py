import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, EnemyDefinition, PlayCard,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, FLYING_SLEEVES


@pytest.mark.parametrize(("card", "hits", "remaining_hp"), (
    (FLYING_SLEEVES, 2, 7),
    (FLYING_SLEEVES.upgraded(), 3, 5),
))
def test_flying_sleeves_separate_hits_share_strength_and_consume_block(card, hits,
                                                                         remaining_hp):
    state = new_game(deck=(card.key,), cards=CARDS, enemy_hp=10,
                     hand_size=1, enemy_attack=0)
    state.enemy_block = 1
    state.player_strength = 1
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_block, played.energy) == (remaining_hp, 0, 2)
    tokens = mechanic_tokens(card)
    assert sum(token.effect_type == EffectType.DEAL_DAMAGE and
               token.target == Target.ENEMY for token in tokens) == hits


def test_flying_sleeves_and_upgrade_retain_at_turn_end():
    for card in (FLYING_SLEEVES, FLYING_SLEEVES.upgraded()):
        state = new_game(deck=(card.key,), cards=CARDS,
                         hand_size=1, enemy_attack=0)
        retained = step(state, EndTurn())
        assert retained.hand == [card.key]
        assert retained.discard_pile == []
        assert any(token.kind == 8 for token in mechanic_tokens(card))


def test_flying_sleeves_variants_are_registered():
    assert CARDS[FLYING_SLEEVES.key] is FLYING_SLEEVES
    assert CARDS[FLYING_SLEEVES.upgraded().key] is FLYING_SLEEVES.upgraded()


@pytest.mark.parametrize(("card", "remaining_hp"), (
    (FLYING_SLEEVES, 9), (FLYING_SLEEVES.upgraded(), 8),
))
def test_flying_sleeves_keeps_all_hits_on_the_chosen_enemy(card, remaining_hp):
    state = new_game(deck=(), cards=CARDS, enemies=(
        EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
    state.hand = [card.key]
    state.enemy_members[1].block = 1

    played = step(state, PlayCard(0, enemy_index=1))

    assert [(enemy.hp, enemy.block) for enemy in played.enemy_members] == [
        (10, 0), (remaining_hp, 0)]
