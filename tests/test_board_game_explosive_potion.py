from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import UsePotion, new_game, step
from spire_rl.game.content.board_game.enemies import RED_LOUSE
from spire_rl.game.content.board_game.potions import EXPLOSIVE_POTION, POTIONS
from spire_rl.game.definitions import DamageKind, EffectType, Target


def test_explosive_potion_normal_area_damage_triggers_curl_up():
    assert POTIONS[EXPLOSIVE_POTION.key] is EXPLOSIVE_POTION
    state = new_game(enemy=RED_LOUSE, potions=(EXPLOSIVE_POTION,))
    after = step(state, UsePotion(0))
    assert (after.enemy_hp, after.enemy_block, after.enemy_curl_up) == (1, 2, 0)
    assert after.potions == []


def test_explosive_potion_uses_vulnerable_but_not_player_strength():
    state = new_game(enemy_hp=10, potions=(EXPLOSIVE_POTION,))
    state.enemy_vulnerable = 1
    state.player_strength = 3
    after = step(state, UsePotion(0))
    assert (after.enemy_hp, after.enemy_vulnerable) == (6, 1)
    tokens = mechanic_tokens(EXPLOSIVE_POTION)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_ENEMIES
               and token.damage_kind == DamageKind.NORMAL for token in tokens)
