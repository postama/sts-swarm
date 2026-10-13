from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.cards import DEADLY_POISON
from spire_rl.game.content.board_game.powers import POISON, POISON_PROCCER


def test_applying_poison_installs_source_proccer_and_ticks_once():
    poison = CardDefinition("auto_poison_proccer_fixture", 0, (
        Effect(EffectType.APPLY_POISON, 3, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={poison.key: poison}, enemy_hp=10,
                     enemy_attack=0)
    state.hand = [poison.key]
    applied = step(state, PlayCard(0))
    assert applied.power_stacks[POISON_PROCCER.key] == 1
    assert applied.enemy_power_stacks[POISON.key] == 3
    assert step(applied, EndTurn()).enemy_hp == 7


def test_multiplying_existing_poison_also_installs_proccer():
    multiply = CardDefinition("auto_poison_multiplier_fixture", 0, (
        Effect(EffectType.MULTIPLY_POISON, 2, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={multiply.key: multiply}, enemy_hp=40,
                     enemy_attack=0)
    state.hand = [multiply.key]
    state.enemy_poison = 15
    multiplied = step(state, PlayCard(0))
    assert multiplied.enemy_poison == 30
    assert multiplied.power_stacks[POISON_PROCCER.key] == 1
    assert multiplied.enemy_power_stacks[POISON.key] == 30
    assert step(multiplied, EndTurn()).enemy_hp == 10


def test_source_deadly_poison_uses_the_shared_poison_status():
    state = new_game(deck=(DEADLY_POISON.key,),
                     cards={DEADLY_POISON.key: DEADLY_POISON}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_poison == result.enemy_power_stacks[POISON.key] == 1
