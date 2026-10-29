from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, EffectType, EndTurn, PlayCard,
                           Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import STRIKE_RED
from spire_rl.game.content.board_game.relics import NILRYS_CODEX, RELICS, VAJRA


def test_vajra_strength_on_die_two_expires_at_end_of_turn():
    state = new_game(seed=20, deck=(), relics=(VAJRA,), enemy_attack=0)
    assert state.enemy_roll == 2
    assert (state.player_strength, state.temporary_strength) == (1, 1)
    ended = step(state, EndTurn())
    assert ended.enemy_roll == 1
    assert ended.player_strength == 0
    assert ended.temporary_strength == 0

    repeated = new_game(seed=11, deck=(), relics=(VAJRA,), enemy_attack=0)
    repeated = step(repeated, EndTurn())
    assert repeated.enemy_roll == 2
    assert (repeated.player_strength, repeated.temporary_strength) == (1, 1)


def test_vajra_copy_respects_strength_cap():
    state = new_game(seed=1, deck=(), relics=(NILRYS_CODEX, VAJRA),
                     enemy_attack=0)
    state.player_strength = 8
    copied = step(state, CopyDieAbility(1))
    assert copied.player_strength == 8
    assert copied.temporary_strength == 0
    assert copied.die_copy_two == 0


def test_vajra_die_two_strength_increases_attack_damage_this_turn():
    state = new_game(seed=20, deck=(STRIKE_RED.key,),
                     cards={STRIKE_RED.key: STRIKE_RED},
                     hand_size=1, relics=(VAJRA,), enemy_hp=10,
                     enemy_attack=0)
    assert (state.enemy_roll, state.player_strength) == (2, 1)
    played = step(state, PlayCard(0))
    assert played.enemy_hp == 8


def test_vajra_encoder_marks_temporary_strength_and_two_eligibility():
    assert RELICS[VAJRA.key] is VAJRA
    tokens = mechanic_tokens(VAJRA)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert any(t.kind == 30 for t in tokens)
    assert sum(t.effect_type == EffectType.GAIN_TEMP_STRENGTH for t in tokens) == 2
    assert any(t.effect_type == EffectType.GAIN_TEMP_STRENGTH
               and t.target == Target.SELF
               and t.resource == Resource.PLAYER_STRENGTH
               and t.min_enemy_roll == t.max_enemy_roll
               for t in tokens)
