from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_orb_type_evoke_bonus_changes_only_matching_orb():
    card = CardDefinition("evoke_bonus", 0, (
        Effect(EffectType.GAIN_ORB_TYPE_EVOKE_BONUS, 2, Target.SELF, orb=LIGHTNING),
        Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=FROST),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                     orb_slots=1, enemy_attack=0)
    state.orbs = [LIGHTNING]
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 4
    assert result.orbs == [FROST]
    assert result.orb_type_evoke_bonuses == {LIGHTNING.key: 2}
    assert state.orb_type_evoke_bonuses == {}


def test_orb_type_evoke_bonus_encodes_target_orb():
    card = CardDefinition("evoke_bonus", 0, (
        Effect(EffectType.GAIN_ORB_TYPE_EVOKE_BONUS, 2, Target.SELF, orb=FROST),))
    assert any(token.entity_type == 5 for token in mechanic_tokens(card))
    assert mechanic_tokens(card) != mechanic_tokens(replace(card, key="other", effects=(
        Effect(EffectType.GAIN_ORB_TYPE_EVOKE_BONUS, 2, Target.SELF, orb=LIGHTNING),)))
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_ORB_TYPE_EVOKE_BONUS, 2, Target.SELF)
