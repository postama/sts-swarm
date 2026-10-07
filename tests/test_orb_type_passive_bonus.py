import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_orb_type_bonus_changes_only_matching_passive():
    card = CardDefinition("lightning_bonus", 0, (
        Effect(EffectType.GAIN_ORB_TYPE_PASSIVE_BONUS, 2, Target.SELF, orb=LIGHTNING),))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                     enemy_attack=2)
    state.orbs = [LIGHTNING, FROST]
    boosted = step(state, PlayCard(0))
    assert boosted.orb_type_passive_bonuses == {LIGHTNING.key: 2}
    result = step(boosted, EndTurn())
    assert result.enemy_hp == state.enemy_hp - 3
    assert result.player_hp == state.player_hp - 1
    assert state.orb_type_passive_bonuses == {}


def test_orb_type_bonus_encodes_target_orb_and_magnitude():
    lightning = CardDefinition("lightning", 0, (
        Effect(EffectType.GAIN_ORB_TYPE_PASSIVE_BONUS, 1, Target.SELF, orb=LIGHTNING),))
    frost = CardDefinition("frost", 0, (
        Effect(EffectType.GAIN_ORB_TYPE_PASSIVE_BONUS, 1, Target.SELF, orb=FROST),))
    assert mechanic_tokens(lightning) != mechanic_tokens(frost)
    assert any(token.entity_type == 5 for token in mechanic_tokens(lightning))
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_ORB_TYPE_PASSIVE_BONUS, 1, Target.SELF)
