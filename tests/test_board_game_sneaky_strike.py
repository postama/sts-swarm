import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import DiscardCard, EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, PREPARED, SNEAKY_STRIKE


@pytest.mark.parametrize("key,damage", (("BGSneakyStrike", 3), ("BGSneakyStrike+", 4)))
def test_sneaky_strike_refunds_energy_only_after_discard(key, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [key]
    without_discard = step(state, PlayCard(0))
    assert (without_discard.enemy_hp, without_discard.energy) == (10 - damage, 1)

    ready = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    ready.hand = [PREPARED.key, key, "BGDefend_G"]
    pending = step(ready, PlayCard(0))
    discarded = step(pending, DiscardCard(1))
    assert discarded.hand == [key]
    after = step(discarded, PlayCard(0))
    assert (after.enemy_hp, after.energy) == (10 - damage, 3)


def test_sneaky_strike_is_registered_and_encodes_condition():
    assert CARDS[SNEAKY_STRIKE.key] is SNEAKY_STRIKE
    assert CARDS[SNEAKY_STRIKE.upgrade.key] is SNEAKY_STRIKE.upgrade
    for card in (SNEAKY_STRIKE, SNEAKY_STRIKE.upgrade):
        assert card.strike
        tokens = mechanic_tokens(card)
        assert [token.effect_type for token in tokens if token.effect_type] == [
            EffectType.DEAL_DAMAGE, EffectType.GAIN_ENERGY_IF_DISCARDED_THIS_TURN]
        assert any(token.effect_type == EffectType.GAIN_ENERGY_IF_DISCARDED_THIS_TURN and
                   token.resource == Resource.CARDS_DISCARDED_THIS_TURN for token in tokens)
