import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, HYPERBEAM
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


@pytest.mark.parametrize("card,damage", ((HYPERBEAM, 5),
                                         (HYPERBEAM.upgraded(), 7)))
def test_hyperbeam_damages_then_removes_orbs_without_evoking(card, damage):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0, enemy_hp=30)
    state.hand = [card.key]
    state.orbs = [LIGHTNING, FROST]
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.block, played.orbs) == (
        state.enemy_hp - damage, 0, []
    )
    assert state.orbs == [LIGHTNING, FROST]


def test_hyperbeam_encoder_preserves_area_damage_and_remove_order():
    tokens = [token for token in mechanic_tokens(HYPERBEAM)
              if token.effect_type in (EffectType.DEAL_DAMAGE,
                                       EffectType.REMOVE_ALL_ORBS)]
    assert [(token.effect_type, token.target) for token in tokens] == [
        (EffectType.DEAL_DAMAGE, Target.ALL_ENEMIES),
        (EffectType.REMOVE_ALL_ORBS, Target.SELF),
    ]
    assert tokens[0].amount == math.log1p(5)
