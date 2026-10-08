from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, LockDieRoll, Resource,
                           Trigger, UseRelic, legal_actions, new_game, step)
from spire_rl.game.content.board_game.powers import INVINCIBLE_PLAYER
from spire_rl.game.content.board_game.relics import (CAPTAINS_WHEEL,
                                                     GAMBLING_CHIP,
                                                     INCENSE_BURNER, RELICS)


def test_gambling_chip_reroll_changes_which_die_relic_fires():
    relics = (GAMBLING_CHIP, CAPTAINS_WHEEL, INCENSE_BURNER)
    state = new_game(seed=4, deck=(), relics=relics, enemy_attack=0)
    assert state.enemy_roll == 3
    assert state.block == 0
    assert not state.die_roll_locked
    accepted = step(state, LockDieRoll())
    assert accepted.block == 3
    assert accepted.player_hp_loss_cap_remaining is None

    rerolled = step(state, UseRelic(0))
    assert rerolled.enemy_roll == 6
    assert rerolled.relic_uses[0] == 1
    assert legal_actions(rerolled) == (LockDieRoll(),)
    locked = step(rerolled, LockDieRoll())
    assert locked.block == 0
    assert locked.power_stacks[INVINCIBLE_PLAYER.key] == 1
    assert locked.player_hp_loss_cap_remaining == 1
    assert UseRelic(0) not in legal_actions(locked)
    assert step(locked, EndTurn()).die_roll_locked


def test_gambling_chip_encoder_marks_one_reroll_of_die():
    assert RELICS[GAMBLING_CHIP.key] is GAMBLING_CHIP
    tokens = mechanic_tokens(GAMBLING_CHIP)
    assert any(t.trigger == Trigger.DIE_MODIFY for t in tokens)
    assert any(t.kind == 29 for t in tokens)
    effect = next(t for t in tokens if t.effect_type == EffectType.REROLL_DIE)
    assert effect.resource == Resource.DIE_ROLL
