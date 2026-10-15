from spire_rl.game import ChooseEnemyTarget, EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, NOXIOUS_FUMES, SADISTIC_NATURE


def test_fumes_poison_triggers_sadistic_damage_at_turn_start():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [SADISTIC_NATURE.key, NOXIOUS_FUMES.key]
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    after = step(step(powered, EndTurn()), ChooseEnemyTarget(0))
    assert after.enemy_poison == 1
    assert after.enemy_hp == 19


def test_fumes_at_poison_cap_does_not_add_tokens_or_trigger_damage():
    state = new_game(deck=(), cards=CARDS, enemy_hp=40, enemy_attack=0)
    state.hand = [SADISTIC_NATURE.key, NOXIOUS_FUMES.key]
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    powered.enemy_poison = 30
    after = step(step(powered, EndTurn()), ChooseEnemyTarget(0))
    assert after.enemy_poison == 30
    assert after.enemy_hp == 10  # Existing Poison ticks, but Fumes adds no token.
