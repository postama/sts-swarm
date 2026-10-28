from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import LIMIT_BREAK
from spire_rl.game.content.board_game.cards.limit_break import UPGRADED


def test_limit_break_doubles_strength_and_exhausts():
    state = new_game(deck=(LIMIT_BREAK.key,), cards={LIMIT_BREAK.key: LIMIT_BREAK}, hand_size=1)
    state.player_strength = 3
    result = step(state, PlayCard(0))
    assert (result.player_strength, result.exhaust_pile) == (6, [LIMIT_BREAK.key])


def test_upgraded_limit_break_does_not_exhaust():
    assert LIMIT_BREAK.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.player_strength = 5
    result = step(state, PlayCard(0))
    assert (result.player_strength, result.discard_pile) == (8, [UPGRADED.key])


def test_limit_break_doubles_current_strength_without_extending_temporary_gain():
    state = new_game(deck=(LIMIT_BREAK.key,), cards={LIMIT_BREAK.key: LIMIT_BREAK},
                     hand_size=1, enemy_attack=0)
    state.player_strength = 2
    state.temporary_strength = 1
    played = step(state, PlayCard(0))
    assert (played.player_strength, played.temporary_strength) == (4, 1)
    ended = step(played, EndTurn())
    assert (ended.player_strength, ended.temporary_strength) == (3, 0)


def test_limit_break_variants_encode_strength_doubling():
    for card in (LIMIT_BREAK, UPGRADED):
        assert card.cost == 1
        effect = next(token for token in mechanic_tokens(card) if token.effect_type)
        assert effect.effect_type == EffectType.DOUBLE_STRENGTH
        assert effect.target == Target.SELF
        assert effect.resource == Resource.PLAYER_STRENGTH
    assert LIMIT_BREAK.exhaust and not UPGRADED.exhaust
