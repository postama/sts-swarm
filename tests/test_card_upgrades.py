import pytest

from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_upgraded_variant_can_be_played_in_a_deck():
    upgraded = CardDefinition("test+", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),))
    base = CardDefinition("test", 1, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
                          upgrade=upgraded)
    assert base.upgraded() is upgraded
    state = new_game(deck=(upgraded.key,), cards={upgraded.key: upgraded}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (28, 3)


def test_card_without_upgrade_rejects_upgrade_request():
    with pytest.raises(ValueError, match="no upgraded definition"):
        CardDefinition("plain", 0, ()).upgraded()
