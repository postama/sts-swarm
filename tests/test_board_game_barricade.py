from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource, Target,
                           new_game, step)
from spire_rl.game.content.board_game.cards import BARRICADE
from spire_rl.game.content.board_game.cards.barricade import UPGRADED


def test_barricade_keeps_remaining_block_after_enemy_attack():
    state = new_game(deck=(BARRICADE.key,), cards={BARRICADE.key: BARRICADE},
                     hand_size=1, enemy_attack=2)
    state.block = 5
    played = step(state, PlayCard(0))
    assert (played.player_barricade, played.active_powers) == (True, [BARRICADE.key])
    result = step(played, EndTurn())
    assert (result.block, result.player_hp) == (3, 30)


def test_upgraded_barricade_costs_one():
    assert BARRICADE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, result.player_barricade) == (2, True)


def test_source_barricade_retains_block_across_multiple_enemy_turns():
    state = new_game(deck=(BARRICADE.key,), cards={BARRICADE.key: BARRICADE},
                     hand_size=1, enemy_attack=2)
    state.block = 5
    played = step(state, PlayCard(0))
    after_first = step(played, EndTurn())
    after_second = step(after_first, EndTurn())
    assert (after_first.block, after_second.block, after_second.player_hp) == (3, 1, 30)

    for card in (BARRICADE, UPGRADED):
        assert any(token.kind == 5
                   and token.effect_type == EffectType.GAIN_BARRICADE
                   and token.target == Target.SELF
                   and token.resource == Resource.PLAYER_BLOCK
                   for token in mechanic_tokens(card))
