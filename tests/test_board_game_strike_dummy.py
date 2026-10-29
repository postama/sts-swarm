from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import (
    PERFECTED_STRIKE, STRIKE_BLUE, STRIKE_GREEN, STRIKE_RED, STRIKE_WATCHER,
)
from spire_rl.game.content.board_game.relics import STRIKE_DUMMY
from spire_rl.game.definitions import CardTag, EffectType, Resource


def test_strike_dummy_adds_one_damage_to_starter_strike_and_upgrade():
    for card, expected_damage in ((STRIKE_RED, 2), (STRIKE_RED.upgraded(), 3)):
        state = new_game(deck=(card.key,), cards={card.key: card},
                         hand_size=1, relics=(STRIKE_DUMMY,), enemy_hp=20)
        assert step(state, PlayCard(0)).enemy_hp == 20 - expected_damage


def test_strike_dummy_does_not_boost_perfected_strike():
    state = new_game(deck=(PERFECTED_STRIKE.key,),
                     cards={PERFECTED_STRIKE.key: PERFECTED_STRIKE},
                     hand_size=1, relics=(STRIKE_DUMMY,), enemy_hp=20)
    assert step(state, PlayCard(0)).enemy_hp == 17


def test_strike_dummy_boosts_starter_strikes_from_every_character():
    for card in (STRIKE_RED, STRIKE_BLUE, STRIKE_GREEN, STRIKE_WATCHER):
        assert CardTag.STARTER_STRIKE in card.tags
        state = new_game(deck=(card.key,), cards={card.key: card},
                         hand_size=1, relics=(STRIKE_DUMMY,), enemy_hp=20)
        assert step(state, PlayCard(0)).enemy_hp == 20 - card.effects[0].amount - 1


def test_strike_dummy_bonus_is_available_to_semantic_encoder():
    tokens = mechanic_tokens(STRIKE_DUMMY)
    assert any(token.effect_type == EffectType.GAIN_CARD_DAMAGE_BONUS
               and token.card_tag == CardTag.STARTER_STRIKE
               and token.resource == Resource.OUTGOING_NORMAL_DAMAGE
               for token in tokens)
