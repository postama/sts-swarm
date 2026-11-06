import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Stance, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, WINDMILL_STRIKE
from spire_rl.game.content.board_game.relics import NECRONOMICON


@pytest.mark.parametrize(("card", "retained", "damage"), (
    (WINDMILL_STRIKE, False, 2),
    (WINDMILL_STRIKE, True, 5),
    (WINDMILL_STRIKE.upgraded(), False, 2),
    (WINDMILL_STRIKE.upgraded(), True, 7),
))
def test_windmill_strike_retention_increases_one_attack(card, retained, damage):
    state = new_game(deck=(card.key,), cards=CARDS, enemy_hp=12,
                     enemy_attack=0, hand_size=1)
    if retained:
        state = step(state, EndTurn())
        assert state.hand == [card.key]
        assert state.retained_hand_indices == {0}
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.energy) == (12 - damage, 1)


def test_windmill_strike_retained_bonus_precedes_wrath_and_block():
    state = new_game(deck=(WINDMILL_STRIKE.key,), cards=CARDS,
                     enemy_hp=12, enemy_attack=0, hand_size=1)
    state = step(state, EndTurn())
    state.stance = Stance.WRATH
    state.enemy_block = 4
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_block) == (10, 0)


@pytest.mark.parametrize(("retained", "damage"), ((False, 4), (True, 10)))
def test_windmill_strike_replay_preserves_retained_bonus(retained, damage):
    state = new_game(seed=3, deck=(), cards=CARDS,
                     relics=(NECRONOMICON,), enemy_hp=20, enemy_attack=0)
    assert state.attack_replays == 1
    state.hand = [WINDMILL_STRIKE.key]
    state.retained_hand_indices = {0} if retained else set()
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.attack_replays) == (20 - damage, 0)


def test_windmill_strike_variants_encode_retention_bonus_and_strike_tag():
    for card, bonus in ((WINDMILL_STRIKE, 3),
                        (WINDMILL_STRIKE.upgraded(), 5)):
        assert CARDS[card.key] is card
        assert card.retain and card.strike
        tokens = mechanic_tokens(card)
        assert any(token.kind == 78 and token.effect_type == EffectType.DEAL_DAMAGE
                   and token.amount == pytest.approx(math.log1p(bonus))
                   for token in tokens)
        assert len([token for token in tokens if token.kind == 5
                    and token.effect_type == EffectType.DEAL_DAMAGE]) == 1
