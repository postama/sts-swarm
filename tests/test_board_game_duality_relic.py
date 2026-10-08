from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CopyDieAbility, EffectType, Trigger, legal_actions, new_game, step
from spire_rl.game.content.board_game.relics import (DUALITY, LOADED_DIE,
                                                     NILRYS_CODEX, RELICS)


def test_duality_rolled_effects_are_distinct():
    for seed, roll, block, enemy_hp in ((11, 2, 2, 10), (1, 4, 0, 8),
                                        (4, 3, 0, 10)):
        state = new_game(seed=seed, deck=(), relics=(DUALITY,),
                         enemy_hp=10, enemy_attack=0)
        assert (state.enemy_roll, state.block, state.enemy_hp) == (
            roll, block, enemy_hp)


def test_duality_wildcard_copy_offers_block_or_damage():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, DUALITY),
                     enemy_hp=10, enemy_attack=0)
    assert CopyDieAbility(1, 0) in legal_actions(state)
    assert CopyDieAbility(1, 1) in legal_actions(state)
    block = step(state, CopyDieAbility(1, 0))
    damage = step(state, CopyDieAbility(1, 1))
    assert (block.block, block.enemy_hp) == (2, 10)
    assert (damage.block, damage.enemy_hp) == (0, 8)


def test_duality_two_copy_is_fixed_block():
    state = new_game(seed=1, deck=(), relics=(NILRYS_CODEX, DUALITY),
                     enemy_hp=10, enemy_attack=0)
    assert state.enemy_hp == 8
    copied = step(state, CopyDieAbility(1))
    assert (copied.block, copied.enemy_hp) == (2, 8)
    assert CopyDieAbility(1, 1) not in legal_actions(state)


def test_duality_encoder_preserves_choice_and_two_copy():
    assert RELICS[DUALITY.key] is DUALITY
    tokens = mechanic_tokens(DUALITY)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert sum(t.kind == 31 for t in tokens) == 2
    assert any(t.trigger == Trigger.DIE_COPY_TWO_USED for t in tokens)
    assert sum(t.effect_type == EffectType.GAIN_BLOCK for t in tokens) == 3
