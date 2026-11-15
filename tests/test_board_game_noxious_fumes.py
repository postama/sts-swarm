from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import ChooseEnemyTarget, EndTurn, EnemyDefinition, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import NOXIOUS_FUMES
from spire_rl.game.content.board_game.cards.noxious_fumes import UPGRADED
from spire_rl.game.content.board_game.powers import (
    NOXIOUS_FUMES as NOXIOUS_FUMES_POWER, NOXIOUS_FUMES_AOE)
from spire_rl.game.definitions import EffectType, Target
from spire_rl.game import Effect, Trigger
from spire_rl.game.engine import _resolve


def test_noxious_fumes_poison_starts_on_next_turn():
    state = new_game(deck=(NOXIOUS_FUMES.key,), cards={NOXIOUS_FUMES.key: NOXIOUS_FUMES},
                     hand_size=1, enemy_attack=0)
    played = step(state, PlayCard(0))
    assert (played.enemy_poison, played.active_powers) == (0, [NOXIOUS_FUMES.key])
    assert played.power_stacks[NOXIOUS_FUMES_POWER.key] == 1
    pending = step(played, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    assert step(pending, ChooseEnemyTarget(0)).enemy_poison == 1


def test_upgraded_noxious_fumes_chooses_an_enemy_row():
    assert NOXIOUS_FUMES.upgraded() is UPGRADED
    assert UPGRADED.effects[0].target == Target.SELF
    assert UPGRADED.effects[0].power is NOXIOUS_FUMES_AOE
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.power_stacks[NOXIOUS_FUMES_AOE.key], result.enemy_poison) == (1, 0)
    pending = step(result, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    assert step(pending, ChooseEnemyTarget(0)).enemy_poison == 1


def test_fumes_card_encoding_exposes_power_timing_and_target():
    normal = mechanic_tokens(NOXIOUS_FUMES)
    upgraded = mechanic_tokens(UPGRADED)
    assert any(token.effect_type == EffectType.APPLY_POISON
               and token.target == Target.CHOSEN_ENEMY for token in normal)
    assert any(token.effect_type == EffectType.APPLY_POISON
               and token.target == Target.CHOSEN_ENEMY_ROW for token in upgraded)


def test_single_target_fumes_chooses_a_living_enemy_after_draw():
    state = new_game(deck=(), cards={NOXIOUS_FUMES.key: NOXIOUS_FUMES},
                     enemies=(EnemyDefinition("first", 5, 0),
                              EnemyDefinition("second", 5, 0)))
    state.hand = [NOXIOUS_FUMES.key]
    played = step(state, PlayCard(0))
    pending = step(played, EndTurn())
    assert set(legal_actions(pending)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    chosen = step(pending, ChooseEnemyTarget(1))
    assert (chosen.enemy_poison, chosen.turn) == (0, 2)
    chosen.switch_enemy(1)
    assert chosen.enemy_poison == 1


def test_single_target_fumes_power_scales_poison_stacks():
    state = new_game(deck=(), enemies=(EnemyDefinition("first", 5, 0),
                                       EnemyDefinition("second", 5, 0)))
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF,
                           power=NOXIOUS_FUMES_POWER))
    pending = step(state, EndTurn())
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [member.poison for member in chosen.enemy_members] == [0, 2]
    tokens = mechanic_tokens(NOXIOUS_FUMES_POWER)
    assert any(token.trigger == Trigger.TURN_START_AFTER_DRAW for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POISON
               and token.target == Target.CHOSEN_ENEMY for token in tokens)


def test_upgraded_fumes_poison_reaches_only_the_chosen_row():
    enemies = tuple(EnemyDefinition(f"fumes-{index}", 6, 0)
                    for index in range(3))
    state = new_game(deck=(), cards={UPGRADED.key: UPGRADED},
                     enemies=enemies, enemy_rows=(0, 1, 1))
    state.hand = [UPGRADED.key]
    played = step(state, PlayCard(0))
    pending = step(played, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [member.poison for member in chosen.enemy_members] == [0, 1, 1]
    assert chosen.turn == 2


def test_upgraded_fumes_power_scales_poison_in_chosen_row():
    enemies = tuple(EnemyDefinition(f"stacked-fumes-{index}", 6, 0)
                    for index in range(3))
    state = new_game(deck=(), enemies=enemies, enemy_rows=(0, 1, 1))
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF,
                           power=NOXIOUS_FUMES_AOE))
    pending = step(state, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [member.poison for member in chosen.enemy_members] == [0, 2, 2]
    tokens = mechanic_tokens(NOXIOUS_FUMES_AOE)
    assert any(token.trigger == Trigger.TURN_START_AFTER_DRAW for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POISON
               and token.target == Target.CHOSEN_ENEMY_ROW for token in tokens)
