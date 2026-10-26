from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import BULLET_TIME, CARDS, HOLOGRAM


BLOCK = CardDefinition("block-after-bullet-time", 2, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
))
DRAW = CardDefinition("draw-after-bullet-time", 1, (
    Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
))


def test_bullet_time_cost_and_upgrade_match_source():
    assert CARDS[BULLET_TIME.key] is BULLET_TIME
    assert CARDS[BULLET_TIME.upgrade.key] is BULLET_TIME.upgrade
    assert (BULLET_TIME.cost, BULLET_TIME.upgrade.cost) == (3, 2)


def test_bullet_time_frees_current_hand_and_prevents_draw_this_turn():
    cards = {card.key: card for card in (BULLET_TIME, BLOCK, DRAW)}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [BULLET_TIME.key, BLOCK.key, DRAW.key]
    state.draw_pile = [BLOCK.key]
    state = step(state, PlayCard(0))
    assert (state.energy, state.no_draw) == (0, True)
    assert PlayCard(0) in legal_actions(state)
    state = step(state, PlayCard(0))
    assert (state.energy, state.block) == (0, 2)
    state = step(state, PlayCard(0))
    assert (state.hand, state.draw_pile) == ([], [BLOCK.key])
    next_turn = step(state, EndTurn())
    assert not next_turn.no_draw
    assert BLOCK.key in next_turn.hand


def test_bullet_time_encodes_both_rules():
    effects = [t.effect_type for t in mechanic_tokens(BULLET_TIME) if t.effect_type]
    assert effects == [EffectType.PREVENT_DRAW, EffectType.MAKE_CURRENT_HAND_FREE]


def test_bullet_time_discount_excludes_card_retrieved_later():
    cards = {card.key: card for card in (BULLET_TIME, HOLOGRAM, BLOCK)}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [BULLET_TIME.key, HOLOGRAM.key]
    state.discard_pile = [BLOCK.key]

    discounted = step(state, PlayCard(0))
    assert discounted.energy == 0
    assert PlayCard(0, discard_index=0) in legal_actions(discounted)
    retrieved = step(discounted, PlayCard(0, discard_index=0))

    assert retrieved.hand == [BLOCK.key]
    assert PlayCard(0) not in legal_actions(retrieved)
