import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, WALLOP


@pytest.mark.parametrize(("card", "expected_hp", "expected_block"), (
    (WALLOP, 8, 2),
    (WALLOP.upgraded(), 7, 3),
))
def test_wallop_damage_converts_unblocked_hp_loss_to_block(card,
                                                             expected_hp, expected_block):
    state = new_game(deck=(card.key,), cards=CARDS, enemy_hp=10,
                     enemy_attack=0, hand_size=1)
    state.enemy_block = 1
    state.player_strength = 1
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_block,
            played.block, played.energy) == (expected_hp, 0, expected_block, 1)


def test_wallop_overkill_only_gains_block_for_hp_actually_lost():
    state = new_game(deck=(WALLOP.upgraded().key,), cards=CARDS,
                     enemy_hp=1, enemy_attack=0, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.block) == (0, 1)


def test_wallop_gains_no_block_when_enemy_block_absorbs_all_damage():
    state = new_game(deck=(WALLOP.key,), cards=CARDS,
                     enemy_hp=5, enemy_attack=0, hand_size=1)
    state.enemy_block = 2
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_block, played.block) == (5, 0, 0)


def test_wallop_variants_encode_damage_to_block_relation():
    assert CARDS[WALLOP.key] is WALLOP
    assert CARDS[WALLOP.upgraded().key] is WALLOP.upgraded()
    for card in (WALLOP, WALLOP.upgraded()):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.ENEMY for token in tokens)
        assert any(token.kind == 71 and token.target == Target.SELF
                   and token.resource == Resource.PLAYER_BLOCK for token in tokens)
