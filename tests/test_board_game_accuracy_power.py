from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, Resource, Target, UseShiv, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.powers import ACCURACY, POWERS
from spire_rl.game.engine import _resolve


def test_accuracy_stacks_and_boosts_shivs():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    _resolve(state, Effect(EffectType.GAIN_SHIV, 1, Target.SELF))
    for _ in range(2):
        _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ACCURACY))
    assert state.power_stacks[ACCURACY.key] == 2
    assert state.shiv_damage_bonus == 2
    used = step(state, UseShiv())
    assert used.enemy_hp == 17


def test_accuracy_bonus_to_shiv_damage_is_absorbed_by_block_first():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.enemy_block = 2
    _resolve(state, Effect(EffectType.GAIN_SHIV, 1, Target.SELF))
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF,
                           power=ACCURACY))
    used = step(state, UseShiv())
    assert (used.shivs, used.enemy_block, used.enemy_hp) == (0, 0, 9)


def test_accuracy_power_registered_and_encodes_shiv_bonus():
    assert POWERS[ACCURACY.key] is ACCURACY
    assert any(token.effect_type == EffectType.GAIN_SHIV_DAMAGE_BONUS
               and token.resource == Resource.SHIVS for token in mechanic_tokens(ACCURACY))
