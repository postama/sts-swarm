import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CLOAK_AND_DAGGER


@pytest.mark.parametrize("key,shivs", (("BGCloakAndDagger", 1),
                                      ("BGCloakAndDagger+", 2)))
def test_cloak_and_dagger_grants_shivs_and_block(key, shivs):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [key]
    state.player_dexterity = 1
    after = step(state, PlayCard(0))
    assert (after.energy, after.shivs, after.block) == (state.energy - 1, shivs, 2)


def test_cloak_and_dagger_registered_and_encodes_both_effects():
    assert CARDS[CLOAK_AND_DAGGER.key] is CLOAK_AND_DAGGER
    assert CARDS[CLOAK_AND_DAGGER.upgrade.key] is CLOAK_AND_DAGGER.upgrade
    for card in (CLOAK_AND_DAGGER, CLOAK_AND_DAGGER.upgrade):
        tokens = mechanic_tokens(card)
        assert [token.effect_type for token in tokens if token.effect_type] == [
            EffectType.GAIN_SHIV, EffectType.GAIN_BLOCK]
        assert any(token.resource == Resource.SHIVS for token in tokens)
