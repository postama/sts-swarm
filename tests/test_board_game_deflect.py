import pytest
from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DEFLECT


@pytest.mark.parametrize("key,base", (("BGDeflect", 1), ("BGDeflect+", 2)))
@pytest.mark.parametrize("shivs", (0, 1))
def test_deflect_gains_extra_block_only_while_holding_shiv(key, base, shivs):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [key]
    state.shivs = shivs
    state.player_dexterity = 1
    result = step(state, PlayCard(0))
    assert (result.block, result.shivs, result.energy) == (
        base + 1 + (2 if shivs else 0), shivs, state.energy)
    assert CARDS[key].kind == CardKind.SKILL


def test_deflect_registered_and_encodes_shiv_condition():
    assert CARDS[DEFLECT.key] is DEFLECT
    assert CARDS[DEFLECT.upgrade.key] is DEFLECT.upgrade
    for card in (DEFLECT, DEFLECT.upgrade):
        tokens = [token for token in mechanic_tokens(card) if token.effect_type]
        assert [token.effect_type for token in tokens] == [
            EffectType.GAIN_BLOCK, EffectType.GAIN_BLOCK]
        assert tokens[1].resource == Resource.SHIVS
        assert tokens[1].min_shivs > 0


def test_deflect_shiv_bonus_checks_presence_without_scaling_count():
    for card, base in ((DEFLECT, 1), (DEFLECT.upgrade, 2)):
        for shivs in (1, 5):
            state = new_game(deck=(), cards=CARDS)
            state.hand = [card.key]
            state.shivs = shivs
            result = step(state, PlayCard(0))
            assert result.block == base + 1
            assert result.shivs == shivs

        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.amount for token in effects] == [log1p(base), log1p(1)]
        assert effects[1].min_shivs == log1p(1)
