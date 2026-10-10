import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, EffectType, PlayCard, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import BLIND, CARDS, SADISTIC_NATURE
from spire_rl.game.content.board_game.powers import SADISTIC


@pytest.mark.parametrize("card,damage", (
    (SADISTIC_NATURE, 1), (SADISTIC_NATURE.upgrade, 2),
))
def test_sadistic_nature_card_powers_token_damage(card, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key, BLIND.key]
    powered = step(state, PlayCard(0))
    assert powered.energy == state.energy - 1
    assert powered.power_stacks[SADISTIC.key] == damage
    blinded = step(powered, PlayCard(0))
    assert blinded.enemy_weak == 1
    assert blinded.enemy_hp == 20 - damage


def test_sadistic_nature_card_stacks_base_and_upgrade():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [SADISTIC_NATURE.key, SADISTIC_NATURE.upgrade.key, BLIND.key]
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    assert powered.power_stacks[SADISTIC.key] == 3
    assert step(powered, PlayCard(0)).enemy_hp == 17


def test_sadistic_nature_registered_and_encodes_trigger():
    assert CARDS[SADISTIC_NATURE.key] is SADISTIC_NATURE
    assert CARDS[SADISTIC_NATURE.upgrade.key] is SADISTIC_NATURE.upgrade
    for card in (SADISTIC_NATURE, SADISTIC_NATURE.upgrade):
        assert card.kind == CardKind.POWER
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.trigger == Trigger.ENEMY_DEBUFF_TOKENS_APPLIED
                   for token in tokens)
