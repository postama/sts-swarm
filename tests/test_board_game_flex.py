from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import FLEX
from spire_rl.game.content.board_game.cards.flex import UPGRADED


def test_flex_grants_temporary_strength_and_exhausts():
    state = new_game(deck=(FLEX.key,), cards={FLEX.key: FLEX}, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.player_strength, played.temporary_strength, played.exhaust_pile) == (1, 1, [FLEX.key])
    expired = step(played, EndTurn())
    assert (expired.player_strength, expired.temporary_strength) == (0, 0)


def test_upgraded_flex_does_not_exhaust():
    assert FLEX.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.discard_pile == [UPGRADED.key]


def test_flex_only_schedules_strength_it_can_gain_under_the_cap():
    state = new_game(deck=(FLEX.key,), cards={FLEX.key: FLEX}, hand_size=1)
    state.player_strength = 8
    capped = step(state, PlayCard(0))
    assert (capped.player_strength, capped.temporary_strength) == (8, 0)
    assert (step(capped, EndTurn()).player_strength) == 8

    state.player_strength = 7
    gained = step(state, PlayCard(0))
    assert (gained.player_strength, gained.temporary_strength) == (8, 1)
    assert (step(gained, EndTurn()).player_strength) == 7


def test_temporary_strength_has_typed_strength_model_input():
    for card in (FLEX, UPGRADED):
        assert any(token.effect_type == EffectType.GAIN_TEMP_STRENGTH
                   and token.target == Target.SELF
                   and token.resource == Resource.PLAYER_STRENGTH
                   for token in mechanic_tokens(card))
