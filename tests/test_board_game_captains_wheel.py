from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Trigger, new_game, step
from spire_rl.game.content.board_game.relics import CAPTAINS_WHEEL, RELICS


def test_captains_wheel_gives_three_block_only_on_locked_three():
    on_three = new_game(seed=4, deck=(), relics=(CAPTAINS_WHEEL,),
                        enemy_attack=4)
    off_three = new_game(seed=0, deck=(), relics=(CAPTAINS_WHEEL,),
                         enemy_attack=4)
    assert (on_three.enemy_roll, on_three.block) == (3, 3)
    assert (off_three.enemy_roll, off_three.block) == (6, 0)
    result = step(on_three, EndTurn())
    assert result.player_hp == on_three.player_hp - 1


def test_captains_wheel_encoder_links_die_three_to_block():
    assert RELICS[CAPTAINS_WHEEL.key] is CAPTAINS_WHEEL
    tokens = mechanic_tokens(CAPTAINS_WHEEL)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    block = next(t for t in tokens if t.effect_type == EffectType.GAIN_BLOCK)
    assert block.enemy_roll_condition == 1
    assert block.amount > 0
