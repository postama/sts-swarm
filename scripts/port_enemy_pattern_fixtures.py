"""Real Python enemy-pattern replays with explicit round-roll coupling for script-only enemies."""
import json
from pathlib import Path

from spire_rl.game import Effect, EffectType, EndTurn, EnemyDefinition, Target, new_game, step
from spire_rl.game.definitions import EnemyMove, ScriptedEnemyMove
from spire_rl.game.engine import _current_enemy_move, _set_enemy_move_for_roll


def effect(op, amount=1):
    return Effect({"hit": EffectType.DEAL_DAMAGE, "block": EffectType.GAIN_BLOCK,
                   "strength": EffectType.GAIN_STRENGTH}[op], amount,
                  Target.PLAYER if op == "hit" else Target.ENEMY)


def definition(kind):
    die = (EnemyMove("jab", (1, 2, 3), (effect("hit"),)),
           EnemyMove("grow-hit", (4, 5, 6), (effect("strength"), effect("hit", 2)),
                     intent_effects=(effect("block", 2),)))
    if kind == "die":
        return EnemyDefinition(kind, 30, 0, moves=die)
    if kind == "hybrid":
        return EnemyDefinition(kind, 30, 0, moves=die, scripted_moves=(
            ScriptedEnemyMove("open-block", (effect("block"),)),
            ScriptedEnemyMove("open-grow", (effect("strength"),))))
    if kind == "loop":
        return EnemyDefinition(kind, 30, 0, scripted_moves=(
            ScriptedEnemyMove("open-block", (effect("block"),)),
            ScriptedEnemyMove("jab", (effect("hit"),)),
            ScriptedEnemyMove("grow-hit", (effect("strength"), effect("hit", 2)))), scripted_loop_start=1)
    return EnemyDefinition(kind, 30, 0, scripted_moves=(
        ScriptedEnemyMove("jump", (effect("block"),), next_move_index=2),
        ScriptedEnemyMove("unused", (effect("hit", 7),)),
        ScriptedEnemyMove("return", (effect("hit"),), next_move_index=0)))


def couple_roll(state, enemy):
    if not enemy.moves:
        roll = int(state.rng.random() * 6) + 1
        _set_enemy_move_for_roll(state, roll)
        state.initial_die_roll = roll


def snapshot(state):
    move = _current_enemy_move(state)
    return {"hp": state.player_hp, "enemy_block": state.enemy_block, "enemy_strength": state.enemy_strength,
            "turn": state.turn, "turns_taken": state.enemy_turns_taken,
            "forced_index": state.enemy_forced_move_index, "index": state.enemy_move_index,
            "kind": "script" if isinstance(move, ScriptedEnemyMove) else "die",
            "face": state.enemy_roll, "rng_state": state.rng.state}


def fixtures():
    cases = []
    for kind in ("die", "hybrid", "loop", "jump"):
        for seed in (0, 1, 42):
            enemy = definition(kind)
            state = new_game(deck=(), enemy=enemy, seed=seed, player_hp=100, player_max_hp=100)
            couple_roll(state, enemy)
            initial = snapshot(state)
            turns = []
            for _ in range(8):
                state = step(state, EndTurn())
                couple_roll(state, enemy)
                turns.append(snapshot(state))
            cases.append({"kind": kind, "seed": seed, "coupled_round_roll": not bool(enemy.moves),
                          "initial": initial, "turns": turns})
    return {"schema_version": 1, "classification": "python_parity_with_explicit_round_roll_coupling",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/enemy_patterns.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
