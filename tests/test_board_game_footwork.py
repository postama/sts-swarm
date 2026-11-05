from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, FOOTWORK
from spire_rl.game.content.board_game.cards.footwork import UPGRADED
from spire_rl.game.content.board_game.powers import DEXTERITY
from spire_rl.game.definitions import EffectType


def test_footwork_grants_persistent_dexterity_and_enters_power_zone():
    state = new_game(deck=(FOOTWORK.key,), cards={FOOTWORK.key: FOOTWORK}, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.player_dexterity, played.energy, played.active_powers) == (
        1, 1, [FOOTWORK.key]
    )
    assert step(played, EndTurn()).player_dexterity == 1
    assert played.power_stacks[DEXTERITY.key] == 1
    assert FOOTWORK.effects[0].type == EffectType.APPLY_POWER
    assert FOOTWORK.effects[0].power is DEXTERITY


def test_upgraded_footwork_is_retained_until_played():
    assert FOOTWORK.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED},
                     hand_size=1, enemy_attack=0)
    retained = step(state, EndTurn())
    assert retained.hand == [UPGRADED.key]
    played = step(retained, PlayCard(0))
    assert (played.player_dexterity, played.active_powers, played.hand) == (
        1, [UPGRADED.key], []
    )


def test_footwork_dexterity_increases_later_card_block_and_is_encoded():
    for footwork in (FOOTWORK, UPGRADED):
        state = new_game(deck=(), cards=CARDS, enemy_attack=0)
        state.hand = [footwork.key, "BGDefend_G"]
        powered = step(state, PlayCard(0))
        defended = step(powered, PlayCard(0))
        assert defended.block == 2
        assert defended.player_dexterity == 1

        tokens = mechanic_tokens(footwork)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.amount == log1p(1) for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_BLOCK
                   and token.resource == Resource.PLAYER_DEXTERITY
                   and token.amount == log1p(1) for token in tokens)
    assert any(token.kind == 8 for token in mechanic_tokens(UPGRADED))
