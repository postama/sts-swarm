from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.relics import GOLDEN_IDOL, RELICS


def test_golden_idol_grants_one_gold_on_victory_only():
    winning = new_game(deck=(STRIKE_RED.key,), cards=CARDS,
                       relics=(GOLDEN_IDOL,), enemy_hp=1,
                       player_gold=2, hand_size=1)
    won = step(winning, PlayCard(0))
    assert (won.winner, won.player_gold, winning.player_gold) == ("player", 3, 2)

    ongoing = new_game(deck=(STRIKE_RED.key,), cards=CARDS,
                       relics=(GOLDEN_IDOL,), enemy_hp=10,
                       player_gold=2, hand_size=1)
    played = step(ongoing, PlayCard(0))
    assert (played.winner, played.player_gold) == (None, 2)


def test_golden_idol_is_registered_and_encodes_victory_gold_gain():
    assert RELICS[GOLDEN_IDOL.key] is GOLDEN_IDOL
    tokens = mechanic_tokens(GOLDEN_IDOL)
    assert any(token.trigger == Trigger.VICTORY for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_GOLD
               and token.resource == Resource.PLAYER_GOLD for token in tokens)
