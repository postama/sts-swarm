from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource, Target,
                           Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import METALLICIZE
from spire_rl.game.content.board_game.cards.metallicize import UPGRADED


def test_metallicize_grants_one_block_each_turn():
    state = new_game(deck=(METALLICIZE.key,), cards={METALLICIZE.key: METALLICIZE},
                     hand_size=1, enemy_attack=2)
    played = step(state, PlayCard(0))
    assert (played.player_metallicize, played.active_powers) == (1, [METALLICIZE.key])
    next_turn = step(played, EndTurn())
    assert next_turn.player_hp == 29
    later = step(next_turn, EndTurn())
    assert later.player_hp == 28


def test_upgraded_metallicize_costs_zero():
    assert METALLICIZE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, result.player_metallicize) == (3, 1)


def test_metallicize_stacks_block_before_enemy_attack():
    cards = {card.key: card for card in (METALLICIZE, UPGRADED)}
    state = new_game(deck=tuple(cards), cards=cards, hand_size=2,
                     enemy_attack=3)
    state = step(state, PlayCard(state.hand.index(METALLICIZE.key)))
    state = step(state, PlayCard(state.hand.index(UPGRADED.key)))
    assert state.player_metallicize == 2
    next_turn = step(state, EndTurn())
    assert next_turn.player_hp == 29


def test_metallicize_variants_encode_delayed_block():
    for card, cost in ((METALLICIZE, 1), (UPGRADED, 0)):
        assert card.power and card.cost == cost
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.GAIN_METALLICIZE
                   and token.target == Target.SELF
                   and token.resource == Resource.PLAYER_BLOCK
                   for token in tokens)
        assert any(token.kind == 305
                   and token.effect_type == EffectType.GAIN_BLOCK
                   and token.trigger == Trigger.END_TURN
                   and token.resource == Resource.PLAYER_BLOCK
                   for token in tokens)
