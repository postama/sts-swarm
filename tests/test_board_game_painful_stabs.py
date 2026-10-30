from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, EnemyDefinition, Target, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.powers import PAINFUL_STABS, POWERS
from spire_rl.game.definitions import ScriptedEnemyMove


def test_painful_stabs_reacts_to_each_hit_that_reaches_hp():
    enemy = EnemyDefinition("painful-stabs-two-hits", hp=5, attack=0,
                            prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                      Target.ENEMY,
                                                      power=PAINFUL_STABS),),
                            scripted_moves=(ScriptedEnemyMove("two_hits", (
                                Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
                                Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
                            )),))
    unblocked = step(new_game(deck=(), cards=CARDS, enemy=enemy), EndTurn())
    assert (unblocked.player_hp, unblocked.hand.count("BGDazed")) == (28, 2)
    blocked = new_game(deck=(), cards=CARDS, enemy=enemy)
    blocked.block = 1
    partly_blocked = step(blocked, EndTurn())
    assert (partly_blocked.player_hp,
            partly_blocked.hand.count("BGDazed")) == (29, 1)


def test_painful_stabs_adds_dazed_only_for_unblocked_enemy_hit():
    enemy = EnemyDefinition("painful-stabs-test", hp=5, attack=0,
                            prebattle_effects=(Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                                                      power=PAINFUL_STABS),),
                            scripted_moves=(ScriptedEnemyMove("stab", (
                                Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
                            )),))
    state = new_game(deck=(), cards=CARDS, enemy=enemy)
    assert state.enemy_power_stacks == {PAINFUL_STABS.key: 1}
    after = step(state, EndTurn())
    assert (after.player_hp, after.hand.count("BGDazed")) == (29, 1)

    blocked = new_game(deck=(), cards=CARDS, enemy=enemy)
    blocked.block = 1
    after_blocked = step(blocked, EndTurn())
    assert (after_blocked.player_hp, after_blocked.hand.count("BGDazed")) == (30, 0)


def test_painful_stabs_is_registered_and_encodes_hit_trigger():
    assert POWERS[PAINFUL_STABS.key] is PAINFUL_STABS
    tokens = mechanic_tokens(PAINFUL_STABS)
    assert any(token.trigger == Trigger.ENEMY_HP_DAMAGE_DEALT for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP and
               token.target == Target.PLAYER for token in tokens)
