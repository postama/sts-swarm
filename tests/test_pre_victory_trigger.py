from spire_rl.game import (Effect, EffectType, PlayCard, RelicDefinition,
                           Target, Trigger, TriggeredEffect, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED


PRE_VICTORY = RelicDefinition("pre-victory-test", (
    TriggeredEffect(Trigger.PRE_VICTORY, 1.0, (
        Effect(EffectType.HEAL_TO_HP, 4, Target.SELF),
    ), max_player_hp_exclusive=4),
))
VICTORY = RelicDefinition("victory-test", (
    TriggeredEffect(Trigger.VICTORY, 1.0, (
        Effect(EffectType.HEAL, 1, Target.SELF),
    )),
))


def test_pre_victory_trigger_precedes_victory_regardless_of_relic_order():
    for relics in ((PRE_VICTORY, VICTORY), (VICTORY, PRE_VICTORY)):
        state = new_game(deck=(STRIKE_RED.key,), cards=CARDS,
                         relics=relics, enemy_hp=1, player_hp=3,
                         player_max_hp=6, hand_size=1)
        result = step(state, PlayCard(0))
        assert (result.winner, result.player_hp) == ("player", 5)
