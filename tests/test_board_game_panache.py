import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, EffectType, EndTurn, PlayCard, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, PANACHE
from spire_rl.game.content.board_game.powers import PANACHE as PANACHE_POWER


@pytest.mark.parametrize("card,damage", ((PANACHE, 3), (PANACHE.upgrade, 5)))
def test_panache_card_grants_power_and_fires_on_empty_hand(card, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    powered = step(state, PlayCard(0))
    assert powered.energy == state.energy
    assert powered.active_powers == [card.key]
    assert powered.power_stacks[PANACHE_POWER.key] == damage
    assert step(powered, EndTurn()).enemy_hp == 20 - damage


def test_panache_card_stacks_base_and_upgrade_damage():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [PANACHE.key, PANACHE.upgrade.key]
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    assert powered.power_stacks[PANACHE_POWER.key] == 8
    assert step(powered, EndTurn()).enemy_hp == 12


def test_panache_card_registered_and_exposes_end_turn_empty_hand_rule():
    assert CARDS[PANACHE.key] is PANACHE
    assert CARDS[PANACHE.upgrade.key] is PANACHE.upgrade
    for card in (PANACHE, PANACHE.upgrade):
        assert card.kind == CardKind.POWER
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.trigger == Trigger.END_TURN_BEFORE_CARDS for token in tokens)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.hand_size_condition == 1 for token in tokens)
