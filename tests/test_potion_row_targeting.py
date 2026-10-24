"""Row-targeted potions offer one choice per occupied enemy row."""

from spire_rl.game import (Effect, EffectType, EnemyDefinition, PotionDefinition,
                           Target, UsePotion, legal_actions, new_game, step)


ROW_POTION = PotionDefinition("test-row-potion", (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY_ROW),
))


def test_row_potion_legal_choices_and_damage():
    enemies = tuple(EnemyDefinition(f"test-row-{index}", 5, 0)
                    for index in range(3))
    state = new_game(deck=(), enemies=enemies, enemy_rows=(0, 1, 1),
                     potions=(ROW_POTION,))
    uses = {action for action in legal_actions(state)
            if isinstance(action, UsePotion)}
    assert uses == {UsePotion(0, enemy_index=0), UsePotion(0, enemy_index=1)}
    after = step(state, UsePotion(0, enemy_index=1))
    assert [member.hp for member in after.enemy_members] == [5, 4, 4]


def test_row_potion_remains_choosable_during_pending_potion_gain():
    enemies = (EnemyDefinition("row-zero", 5, 0),
               EnemyDefinition("row-one", 5, 0))
    state = new_game(deck=(), enemies=enemies, enemy_rows=(0, 1),
                     potions=(ROW_POTION,))
    state.pending_potions = [ROW_POTION]
    uses = {action for action in legal_actions(state)
            if isinstance(action, UsePotion)}
    assert uses == {UsePotion(0, enemy_index=0), UsePotion(0, enemy_index=1)}
