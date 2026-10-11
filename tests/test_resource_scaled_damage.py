import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.relics import MIRACLES


def test_resource_scaled_damage_uses_miracles_before_cost_payment():
    card = CardDefinition("resource_damage_test", 1, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
               scaling_resource=Resource.MIRACLES, bonus_per_resource_unit=2),
    ))
    state = new_game(deck=(), cards={card.key: card}, relics=(MIRACLES,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.energy = 0
    state.miracles = 2
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.miracles, played.current_play_miracles) == (14, 1, None)
    assert (state.miracles, state.enemy_hp) == (2, 20)


def test_resource_scaled_damage_encodes_count_and_coefficient():
    card = CardDefinition("resource_encoding_test", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
               scaling_resource=Resource.MIRACLES, bonus_per_resource_unit=3),
    ))
    assert any(token.kind == 85 and token.resource == Resource.MIRACLES
               and token.effect_type == EffectType.DEAL_DAMAGE
               and token.amount == pytest.approx(math.log1p(3))
               for token in mechanic_tokens(card))


def test_resource_scaled_damage_requires_valid_enemy_damage():
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
               scaling_resource=Resource.MIRACLES, bonus_per_resource_unit=1)
