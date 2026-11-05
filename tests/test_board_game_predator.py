from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, PREDATOR, STRIKE_GREEN
from spire_rl.game.content.board_game.cards.predator import UPGRADED


def test_predator_deals_three_and_draws_two():
    cards = {card.key: card for card in (PREDATOR, STRIKE_GREEN)}
    state = new_game(deck=(PREDATOR.key, STRIKE_GREEN.key, STRIKE_GREEN.key),
                     cards=cards, hand_size=1)
    if PREDATOR.key not in state.hand:
        state.hand = [PREDATOR.key]
        state.draw_pile = [STRIKE_GREEN.key, STRIKE_GREEN.key]
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.hand.count(STRIKE_GREEN.key)) == (27, 2)


def test_upgraded_predator_deals_four():
    assert PREDATOR.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 26


def test_predator_targets_one_enemy_then_draws_two_and_encodes_both_effects():
    for card, damage in ((PREDATOR, 3), (UPGRADED, 4)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [card.key]
        state.draw_pile = [STRIKE_GREEN.key, STRIKE_GREEN.key]
        state.enemy_members[1].block = 1
        result = step(state, PlayCard(0, enemy_index=1))
        assert [enemy.hp for enemy in result.enemy_members] == [10, 10 - (damage - 1)]
        assert result.hand == [STRIKE_GREEN.key, STRIKE_GREEN.key]
        assert result.energy == state.energy - 2

        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.DRAW_CARDS]
        assert [token.target for token in effects] == [Target.ENEMY, Target.SELF]
        assert [token.resource for token in effects] == [
            Resource.ENEMY_HP, Resource.DRAW_PILE_CARDS]
        assert [token.amount for token in effects] == [log1p(damage), log1p(2)]
