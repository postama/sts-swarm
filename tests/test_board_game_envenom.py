import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, ENVENOM
from spire_rl.game.content.board_game.powers import ENVENOM as ENVENOM_POWER


@pytest.mark.parametrize("key,cost", (("BGEnvenom", 3), ("BGEnvenom+", 2)))
def test_envenom_card_grants_poison_on_later_normal_attacks(key, cost):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [key, "BGSlice"]
    powered = step(state, PlayCard(0))
    assert (powered.energy, powered.power_stacks[ENVENOM_POWER.key]) == (
        state.energy - cost, 1)
    attacked = step(powered, PlayCard(0))
    assert (attacked.enemy_hp, attacked.enemy_poison) == (19, 1)


def test_envenom_card_registered_and_encodes_poison_trigger():
    assert CARDS[ENVENOM.key] is ENVENOM
    assert CARDS[ENVENOM.upgrade.key] is ENVENOM.upgrade
    for card in (ENVENOM, ENVENOM.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.trigger == Trigger.PLAYER_NORMAL_ATTACK for token in tokens)
        assert any(token.effect_type == EffectType.APPLY_POISON and
                   token.resource == Resource.ENEMY_POISON for token in tokens)
