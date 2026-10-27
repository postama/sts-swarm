import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.relics import MUTAGENIC_STRENGTH


def test_mutagenic_strength_only_lasts_first_turn():
    state = new_game(relics=(MUTAGENIC_STRENGTH,))
    assert (state.player_strength, state.temporary_strength) == (1, 1)
    state = step(state, EndTurn())
    assert (state.player_strength, state.temporary_strength) == (0, 0)


def test_source_mutagenic_strength_boosts_first_turn_attack_and_preserves_other_strength():
    attack = CardDefinition("mutagenic_attack", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={attack.key: attack},
                     relics=(MUTAGENIC_STRENGTH,), enemy_hp=20, enemy_attack=0)
    state.player_strength += 2
    state.hand = [attack.key]
    attacked = step(state, PlayCard(0))
    assert attacked.enemy_hp == 15
    after_turn = step(attacked, EndTurn())
    assert (after_turn.player_strength, after_turn.temporary_strength) == (2, 0)

    tokens = mechanic_tokens(MUTAGENIC_STRENGTH)
    assert any(token.kind == 4 and token.trigger == Trigger.COMBAT_START
               for token in tokens)
    assert any(token.kind == 5
               and token.effect_type == EffectType.GAIN_TEMP_STRENGTH
               and token.resource == Resource.PLAYER_STRENGTH
               and token.amount == math.log1p(1) for token in tokens)
