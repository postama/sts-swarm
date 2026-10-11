import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Target, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, CONCLUDE, DEFEND_WATCHER
from spire_rl.game.content.board_game.powers import CONCLUSION


@pytest.mark.parametrize(("card", "hits"), (
    (CONCLUDE, 2), (CONCLUDE.upgraded(), 3),
))
def test_conclude_hits_separately_then_blocks_card_play(card, hits):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key, DEFEND_WATCHER.key]
    state.enemy_block = 1
    played = step(state, PlayCard(0))
    assert (played.enemy_block, played.enemy_hp) == (0, 20 - (hits - 1))
    assert played.energy == 2
    assert played.power_stacks[CONCLUSION.key] == 1
    assert not any(isinstance(action, PlayCard) for action in legal_actions(played))
    assert EndTurn() in legal_actions(played)
    assert CONCLUSION.key not in step(played, EndTurn()).power_stacks


def test_conclude_encoder_shows_each_hit_and_play_restriction():
    for card, hits in ((CONCLUDE, 2), (CONCLUDE.upgraded(), 3)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert sum(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.ALL_ENEMIES for token in tokens) == hits
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.kind == 89 for token in tokens)
