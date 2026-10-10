from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.powers import AKABEKO, POWERS
from spire_rl.game.engine import _resolve


def test_akabeko_power_grants_one_strength_until_attack():
    assert POWERS[AKABEKO.key] is AKABEKO
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = ["BGStrike_R"]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=AKABEKO))
    assert (state.player_strength, state.next_attack_strength) == (1, 1)
    attacked = step(state, PlayCard(0))
    assert attacked.enemy_hp == state.enemy_hp - 2
    assert (attacked.player_strength, attacked.next_attack_strength) == (0, 0)
    assert AKABEKO.key not in attacked.power_stacks


def test_akabeko_power_encoding_marks_next_attack_expiry():
    tokens = mechanic_tokens(AKABEKO)
    assert any(token.effect_type == EffectType.GAIN_NEXT_ATTACK_STRENGTH
               for token in tokens)
