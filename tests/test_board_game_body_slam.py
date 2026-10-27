from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.definitions import DamageKind
from spire_rl.game.content.board_game.cards import BODY_SLAM
from spire_rl.game.content.board_game.cards.body_slam import UPGRADED


def test_body_slam_deals_damage_equal_to_current_block():
    state = new_game(deck=(BODY_SLAM.key,), cards={BODY_SLAM.key: BODY_SLAM}, hand_size=1)
    state.block = 4
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy, result.block) == (26, 2, 4)


def test_upgraded_body_slam_costs_zero():
    assert BODY_SLAM.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.block = 3
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (27, 3)


def test_source_body_slam_uses_current_block_as_normal_attack_base():
    state = new_game(deck=(BODY_SLAM.key,), cards={BODY_SLAM.key: BODY_SLAM},
                     hand_size=1, enemy_hp=20)
    state.block = 3
    state.player_strength = 2
    state.enemy_block = 4
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_block, result.block) == (19, 0, 3)

    for card in (BODY_SLAM, UPGRADED):
        assert any(token.kind == 5
                   and token.effect_type == EffectType.DEAL_DAMAGE_EQUAL_BLOCK
                   and token.target == Target.ENEMY
                   and token.damage_kind == DamageKind.NORMAL
                   and token.resource == Resource.PLAYER_BLOCK
                   for token in mechanic_tokens(card))
