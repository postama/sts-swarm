from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EnemyDefinition, UsePotion, legal_actions, new_game, step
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
               and token.target == Target.ENEMY_ROW
               and token.damage_kind == DamageKind.NORMAL for token in tokens)


def test_explosive_potion_chooses_one_occupied_row():
    enemies = tuple(EnemyDefinition(f"row-enemy-{index}", 5, 0)
                    for index in range(3))
    state = new_game(deck=(), enemies=enemies, enemy_rows=(0, 1, 1),
                     potions=(EXPLOSIVE_POTION,))
    choices = {action for action in legal_actions(state)
               if isinstance(action, UsePotion)}
    assert choices == {UsePotion(0, enemy_index=0),
                       UsePotion(0, enemy_index=1)}
    first_row = step(state, UsePotion(0, enemy_index=0))
    second_row = step(state, UsePotion(0, enemy_index=1))
    assert [member.hp for member in first_row.enemy_members] == [3, 5, 5]
    assert [member.hp for member in second_row.enemy_members] == [5, 3, 3]


def test_explosive_potion_resolves_block_per_enemy_in_chosen_row():
    enemies = tuple(EnemyDefinition(f"blocked-row-enemy-{index}", 5, 0)
                    for index in range(3))
    state = new_game(deck=(), enemies=enemies, enemy_rows=(0, 1, 1),
                     potions=(EXPLOSIVE_POTION,))
    state.enemy_block = 2
    state.enemy_members[0].block = 2
    state.enemy_members[1].block = 1
    state.enemy_members[2].block = 3
    after = step(state, UsePotion(0, enemy_index=1))
    assert [(member.hp, member.block) for member in after.enemy_members] == [
        (5, 2), (4, 0), (5, 1)]
