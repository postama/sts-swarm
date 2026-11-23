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


def intent_fixtures(card_definitions=None):
    """Selected declared hits, optional actual defensive card plays; no enemy catalog."""
    from itertools import product
    from spire_rl.game import PlayCard
    from spire_rl.game.engine import _attacking_enemy_count, _enemy_intended_hit_count, _target_enemy
    from spire_rl.game.rng import RNG
    cases = []
    for counts, damage, dead, seed, card, dexterity, block in product(
        ((0, 0, 0), (1, 0, 2), (3, 1, 0), (0, 2, 4)), (0, 2), (None, 0, 2), (0, 42),
        card_definitions or (None,), (0, 2) if card_definitions else (0,), (0, 19) if card_definitions else (0,)
    ):
        enemies = tuple(EnemyDefinition(f"e{i}", 100, 0, moves=(
            EnemyMove("selected", (1, 2, 3, 4, 5, 6), tuple(effect("hit", damage) for _ in range(n))),))
            for i, n in enumerate(counts))
        state = new_game(deck=(), cards={card.key: card} if card else {}, enemies=enemies, player_hp=10)
        for i in range(3):
            with _target_enemy(state, i):
                _set_enemy_move_for_roll(state, 3)
                state.enemy_hp = 0 if i == dead else 100
        state.hand = [card.key] if card else []
        state.energy, state.block, state.player_dexterity, state.rng = 3, block, dexterity, RNG(seed)
        hits = []
        for i in range(3):
            with _target_enemy(state, i):
                hits.append(_enemy_intended_hit_count(state) if state.enemy_hp > 0 else 0)
        after = step(state, PlayCard(0)) if card else state
        enemies_after = []
        for i in range(3):
            with _target_enemy(after, i):
                enemies_after.append(after.enemy_hp)
        cases.append({"counts": counts, "damage": damage, "dead": dead, "seed": seed,
            "key": card.key if card else None, "dexterity": dexterity, "block": block,
            "hits": hits, "attackers": _attacking_enemy_count(state),
            "after": {"enemy_hp": enemies_after, "block": min(20, after.block), "python_block": after.block,
                "energy": after.energy, "hand": after.hand, "discard": after.discard_pile,
                "exhaust": after.exhaust_pile, "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "actual selected Python moves, _enemy_intended_hit_count, _attacking_enemy_count and optional PlayCard; official Block cap", "cases": cases}


if __name__ == "__main__":
    import argparse
    import importlib
    parser = argparse.ArgumentParser()
    parser.add_argument("--intents", action="store_true")
    parser.add_argument("--card", choices=("dark_shackles", "flame_barrier"))
    args = parser.parse_args()
    if args.card:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{args.card}")
        data, name = intent_fixtures((module.CARD, module.UPGRADED)), args.card
    elif args.intents:
        data, name = intent_fixtures(), "enemy_intent_queries"
    else:
        data, name = fixtures(), "enemy_patterns"
    destination = Path(__file__).resolve().parents[1] / f"elixir/test/fixtures/{name}.json"
    destination.write_text(json.dumps(data, separators=(",", ":")) + "\n")
