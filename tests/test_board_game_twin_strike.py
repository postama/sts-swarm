import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, TWIN_STRIKE
from spire_rl.game.content.board_game.cards.twin_strike import UPGRADED


def test_twin_strike_hits_twice_and_strength_applies_per_hit():
    state = new_game(deck=(TWIN_STRIKE.key,), cards={TWIN_STRIKE.key: TWIN_STRIKE}, hand_size=1)
    state.player_strength = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (26, 2)


def test_upgraded_twin_strike_hits_twice_for_two():
    assert TWIN_STRIKE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 26


def test_twin_strike_resolves_block_against_each_hit():
    state = new_game(deck=(TWIN_STRIKE.key,), cards=CARDS, hand_size=1)
    state.enemy_block = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_block, result.enemy_hp) == (0, state.enemy_hp - 1)
    assert state.enemy_block == 1


def test_twin_strike_encoder_preserves_two_hits_and_upgrade_magnitude():
    for card, damage in ((TWIN_STRIKE, 1), (UPGRADED, 2)):
        assert CARDS[card.key] is card
        assert card.strike
        hits = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert len(hits) == 2
        assert all(hit.effect_type == EffectType.DEAL_DAMAGE
                   and hit.resource == Resource.ENEMY_HP
                   and hit.amount == math.log1p(damage) for hit in hits)
