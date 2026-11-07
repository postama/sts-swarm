import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, UPPERCUT


def test_uppercut_deals_damage_then_applies_both_debuffs():
    state = new_game(deck=(UPPERCUT.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable, result.enemy_weak) == (27, 1, 1)


def test_upgraded_uppercut_applies_two_vulnerable_and_one_weak():
    upgraded = UPPERCUT.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable, result.enemy_weak) == (27, 2, 1)


def test_uppercut_encoder_keeps_damage_before_distinct_debuffs():
    for card, vulnerable in ((UPPERCUT, 1), (UPPERCUT.upgraded(), 2)):
        assert CARDS[card.key] is card
        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.APPLY_VULNERABLE,
            EffectType.APPLY_WEAK]
        assert [token.amount for token in effects] == [
            math.log1p(3), math.log1p(vulnerable), math.log1p(1)]
