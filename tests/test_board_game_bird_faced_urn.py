import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import BIRD_FACED_URN, RELICS


def test_bird_faced_urn_gains_block_on_power_play_only():
    assert RELICS[BIRD_FACED_URN.key] is BIRD_FACED_URN
    state = new_game(deck=("BGDark Embrace", "BGStrike_R"), cards=CARDS,
                     hand_size=2, relics=(BIRD_FACED_URN,), enemy_attack=2)
    power_play = step(state, PlayCard(state.hand.index("BGDark Embrace")))
    assert power_play.block == 1
    attack_play = step(power_play, PlayCard(power_play.hand.index("BGStrike_R")))
    assert attack_play.block == 1
    after_enemy = step(attack_play, EndTurn())
    assert after_enemy.player_hp == state.player_hp - 1


def test_bird_faced_urn_encoder_preserves_trigger_and_block_amount():
    tokens = mechanic_tokens(BIRD_FACED_URN)
    assert any(token.trigger == Trigger.POWER_CARD_PLAYED for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.amount == math.log1p(1)
               for token in tokens)


def test_bird_faced_urn_triggers_once_per_power_and_absorbs_damage():
    state = new_game(deck=(), cards=CARDS, relics=(BIRD_FACED_URN,),
                     enemy_attack=3)
    state.hand = ["BGDark Embrace", "BGFeel No Pain"]
    first = step(state, PlayCard(0))
    second = step(first, PlayCard(0))
    assert second.block == 2
    after_enemy = step(second, EndTurn())
    assert (after_enemy.player_hp, after_enemy.block) == (29, 0)
