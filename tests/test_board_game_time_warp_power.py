"""Time Warp follows the source card-play countdown."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           PlayCard, Target, UsePotion, legal_actions, new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, TIME_WARP
from spire_rl.game.content.board_game.potions import CUNNING_POTION
from spire_rl.game.engine import _resolve


CARD = CardDefinition("test-time-warp-card", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
))


def test_time_warp_allows_five_cards_then_blocks_the_sixth():
    state = new_game(deck=(), cards={CARD.key: CARD}, enemy_attack=0)
    state.hand = [CARD.key] * 6
    _resolve(state, Effect(EffectType.APPLY_POWER, 5, Target.PLAYER,
                           power=TIME_WARP))
    for remaining in range(4, -1, -1):
        assert PlayCard(0) in legal_actions(state)
        state = step(state, PlayCard(0))
        assert state.power_stacks[TIME_WARP.key] == remaining
    assert PlayCard(0) not in legal_actions(state)
    assert state.block == 5


def test_time_warp_reapplication_replaces_count_and_encodes_rule():
    assert POWERS[TIME_WARP.key] is TIME_WARP
    state = new_game(deck=(), cards={CARD.key: CARD})
    _resolve(state, Effect(EffectType.APPLY_POWER, 5, Target.PLAYER,
                           power=TIME_WARP))
    _resolve(state, Effect(EffectType.APPLY_POWER, 3, Target.PLAYER,
                           power=TIME_WARP))
    assert state.power_stacks[TIME_WARP.key] == 3
    assert {133, 134}.issubset({token.kind for token in mechanic_tokens(TIME_WARP)})
    assert SemanticEntityEncoder()(TIME_WARP).shape == (64,)


def test_time_warp_ignores_virtual_shivs_but_counts_next_card():
    state = new_game(deck=(), cards={CARD.key: CARD},
                     potions=(CUNNING_POTION,), enemy_hp=20, enemy_attack=0)
    state.hand = [CARD.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.PLAYER,
                           power=TIME_WARP))
    after = step(state, UsePotion(0))
    for _ in range(3):
        after = step(after, ChooseEnemyTarget(0))
        assert after.power_stacks[TIME_WARP.key] == 1
    spent = step(after, PlayCard(0))
    assert spent.power_stacks[TIME_WARP.key] == 0
