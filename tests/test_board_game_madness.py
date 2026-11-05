import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardKind, EffectType, EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, MADNESS, TWIN_STRIKE
from spire_rl.game.content.board_game.powers import FREE_CARD
from spire_rl.game.content.board_game.relics import WRIST_BLADE


@pytest.mark.parametrize("card", (MADNESS, MADNESS.upgrade))
def test_madness_waives_next_attack_cost_and_exhausts(card):
    state = new_game(deck=(), cards=CARDS, relics=(WRIST_BLADE,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [card.key, TWIN_STRIKE.key]
    powered = step(state, PlayCard(0))
    assert powered.energy == state.energy
    assert powered.exhaust_pile == [card.key]
    assert powered.power_stacks[FREE_CARD.key] == 1
    powered.energy = 0
    attacked = step(powered, PlayCard(0))
    assert attacked.energy == 0
    assert attacked.enemy_hp == 16  # Two hits, each boosted by Wrist Blade.
    assert FREE_CARD.key not in attacked.power_stacks


def test_upgraded_madness_retains_until_played():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [MADNESS.upgrade.key]
    after = step(state, EndTurn())
    assert MADNESS.upgrade.key in after.hand
    assert MADNESS.key not in after.hand


def test_madness_registered_and_encodes_temporary_free_play():
    assert CARDS[MADNESS.key] is MADNESS
    assert CARDS[MADNESS.upgrade.key] is MADNESS.upgrade
    assert not MADNESS.retain and MADNESS.upgrade.retain
    for card in (MADNESS, MADNESS.upgrade):
        assert card.kind == CardKind.SKILL
        assert card.exhaust
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.effect_type == EffectType.GRANT_NEXT_CARD_FREE for token in tokens)


def test_madness_waives_next_skill_cost_and_power_expires():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [MADNESS.key, "BGDefend_R"]
    powered = step(state, PlayCard(0))
    powered.energy = 0
    defended = step(powered, PlayCard(0))
    assert defended.block == 1
    assert defended.energy == 0
    assert FREE_CARD.key not in defended.power_stacks

    state.hand = [MADNESS.key]
    unspent = step(state, PlayCard(0))
    assert FREE_CARD.key not in step(unspent, EndTurn()).power_stacks
