import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import BASH, CARDS, STRIKE_RED


def test_bash_applies_vulnerable_for_next_attack():
    state = new_game(deck=(BASH.key, STRIKE_RED.key), cards=CARDS, hand_size=2)
    state.hand = [BASH.key, STRIKE_RED.key]
    state.draw_pile = []
    bashed = step(state, PlayCard(0))
    assert (bashed.enemy_hp, bashed.enemy_vulnerable, bashed.energy) == (28, 1, 1)
    struck = step(bashed, PlayCard(0))
    assert (struck.enemy_hp, struck.enemy_vulnerable) == (26, 0)


def test_upgraded_bash_deals_four_before_applying_vulnerable():
    upgraded = BASH.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable, result.energy) == (26, 1, 1)


def test_bash_reapplies_vulnerable_after_spending_existing_token_at_cap():
    state = new_game(deck=(BASH.key,), cards=CARDS, hand_size=1,
                     enemy_hp=20)
    state.enemy_vulnerable = 3
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable) == (16, 3)


def test_bash_blocked_damage_still_applies_vulnerable():
    state = new_game(deck=(BASH.key,), cards=CARDS, hand_size=1,
                     enemy_hp=20)
    state.enemy_block = 2
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_block,
            result.enemy_vulnerable) == (20, 0, 1)


def test_bash_model_inputs_preserve_effect_order_and_upgrade_damage():
    for card, damage in ((BASH, 2), (BASH.upgraded(), 4)):
        assert [effect.type for effect in card.effects] == [
            EffectType.DEAL_DAMAGE, EffectType.APPLY_VULNERABLE]
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.ENEMY
                   and token.resource == Resource.ENEMY_HP
                   and token.amount == math.log1p(damage) for token in tokens)
        assert any(token.effect_type == EffectType.APPLY_VULNERABLE
                   and token.target == Target.ENEMY
                   and token.resource == Resource.ENEMY_VULNERABLE
                   and token.amount == math.log1p(1) for token in tokens)
