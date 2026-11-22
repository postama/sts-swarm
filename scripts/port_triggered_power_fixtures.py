"""Parameterized actual Power callback fixtures, separate from full-turn timing."""
import argparse
import importlib
import itertools
import json
from pathlib import Path
from spire_rl.game import ChooseEnemyTarget, legal_actions, step, CardDefinition, Effect, EffectType, Stance, Target, Trigger, new_game
from spire_rl.game.engine import _resolve, _trigger
from spire_rl.game.rng import RNG
from spire_rl.game.definitions import EnemyDefinition
from .port_conclude_fixtures import snapshot as row_snapshot


def fixtures(name):
    module = importlib.import_module(f"spire_rl.game.content.board_game.powers.{name}")
    if name in ("berserk", "a_thousand_cuts"):
        return row_callbacks(name, module.POWER)
    if name != "study":
        raise ValueError(f"Add the shared callback scenario for {name}")
    cases = []
    for stacks, stance, blocked, draw_count, seed in itertools.product((1, 2, 4), Stance, (False, True), (0, 1, 4), (0, 42)):
        keys = [f"draw-{i}" for i in range(draw_count)]
        cards = {k: CardDefinition(k, 0, ()) for k in keys}
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand, state.draw_pile, state.stance, state.no_draw = [], list(keys), stance, blocked
        state.rng = RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=module.POWER))
        _trigger(state, Trigger.TURN_START_AFTER_DRAW)
        cases.append({"stacks": stacks, "stance": stance.name.lower(), "blocked": blocked, "draw": keys,
                      "seed": seed, "after": {"hand": state.hand, "draw": state.draw_pile,
                      "stacks": state.power_stacks[module.POWER.key], "rng_state": state.rng.state}})
    return {"schema_version": 1, "reference": f"actual powers.{name}; _resolve/APPLY_POWER and _trigger/TURN_START_AFTER_DRAW", "cases": cases}


def row_callbacks(name, power):
    trigger = {"berserk": Trigger.CARD_EXHAUST, "a_thousand_cuts": Trigger.DRAW_PILE_SHUFFLED}[name]
    cases = []
    for stacks, block, modifiers, seed in itertools.product((1, 2, 4), (0, 1, 3), ((0, 0, 0), (8, 3, 3)), (0, 42)):
        enemies = tuple(EnemyDefinition(f"e{i}", 100, 0) for i in range(4))
        state = new_game(deck=(), cards={}, enemies=enemies, enemy_rows=(0, 0, 1, 1), boss_enemy_index=3)
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block, state.rng = block, RNG(seed)
        for member in state.enemy_members:
            member.block, member.vulnerable = block, modifiers[2]
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power))
        _trigger(state, trigger)
        actions = [a for a in legal_actions(state) if isinstance(a, ChooseEnemyTarget)]
        cases.append({"stacks": stacks, "block": block, "strength": modifiers[0], "weak": modifiers[1],
                      "vulnerable": modifiers[2], "seed": seed, "targets": [a.enemy_index for a in actions],
                      "choices": [{"target": a.enemy_index, "after": row_snapshot(step(state, a))} for a in actions]})
    return {"schema_version": 1, "reference": f"actual powers.{name}; APPLY_POWER, _trigger/{trigger.name}, ChooseEnemyTarget", "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("power")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.write_text(json.dumps(fixtures(args.power), separators=(",", ":")) + "\n")
