"""Retain and per-copy play snapshots from Python checkpoints and real transitions."""
import json
from pathlib import Path

from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn, EnemyDefinition,
                           PlayCard, Target, new_game, step)
from spire_rl.game.definitions import EnemyMove
from spire_rl.game.engine import _set_enemy_move_for_roll
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"hand": list(state.hand), "draw": list(state.draw_pile), "discard": list(state.discard_pile),
            "retained": sorted(state.hand[index] for index in state.retained_hand_indices),
            "enemy_hp": state.enemy_hp, "energy": state.energy, "turn": state.turn,
            "face": state.enemy_roll, "rng_state": state.rng.state}


def fixtures():
    cards = {key: CardDefinition(key, 1, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
                                               bonus_if_retained_last_turn=2),),
                                 retain=True, card_kind=CardKind.ATTACK)
             for key in ("keep-a", "keep-b")}
    cards.update({key: CardDefinition(key, 0, (), card_kind=CardKind.SKILL)
                  for key in ("i1", "i2", "i3", "i4")})
    enemy = EnemyDefinition("retain-fixture", 100, 0, moves=(EnemyMove("idle", (1, 2, 3, 4, 5, 6), ()),))
    cases = []
    for seed in (0, 1, 2, 6, 42):
        state = new_game(deck=(), cards=cards, enemy=enemy, hand_size=2)
        state.hand = ["keep-a", "keep-b"]
        state.draw_pile = ["i1", "i2", "i3", "i4"]
        state.rng = RNG(seed)
        _set_enemy_move_for_roll(state, 3)
        state.initial_die_roll = 3
        initial = snapshot(state)
        steps = []
        for choice in ("end", "end", "keep-a", "end", "keep-b", "end", "end"):
            action = EndTurn() if choice == "end" else PlayCard(state.hand.index(choice))
            state = step(state, action)
            steps.append({"choice": choice, "after": snapshot(state)})
        cases.append({"seed": seed, "initial": initial, "steps": steps})
    return {"schema_version": 1, "classification": "python_parity",
            "scope": "Explicit post-setup checkpoint; two distinct retained physical copies", "cases": cases}


def discount_fixtures(power_definition=None):
    """Actual retained-card cost queries and all legal fixed/X plays, after activation."""
    from itertools import product
    from spire_rl.game import PowerDefinition, Trigger, legal_actions
    from spire_rl.game.engine import _effective_card_cost, _resolve, _trigger
    power = power_definition or PowerDefinition("discount-probe", (), retained_card_cost_discount_per_stack=1)
    cases = []
    for stacks, cost, retained, energy, miracles, seed in product((1, 2, 4), (0, 1, 2, 5, -1), (False, True), (0, 3, 6), (0, 2), (0, 42)):
        card = CardDefinition("probe", cost, (), card_kind=CardKind.SKILL)
        state = new_game(deck=(), cards={"probe": card}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy, state.miracles, state.rng = ["probe"], energy, miracles, RNG(seed)
        state.retained_hand_indices = {0} if retained else set()
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=power))
        _trigger(state, Trigger.END_TURN)  # Activate deferred stacks without drawing or enemy turns.
        actions = [a for a in legal_actions(state) if isinstance(a, PlayCard)]
        results = []
        for action in actions:
            done = step(state, action)
            results.append({"x_energy": action.x_energy, "energy": done.energy, "miracles": done.miracles,
                "hand": done.hand, "discard": done.discard_pile, "retained": sorted(done.retained_hand_indices), "rng_state": done.rng.state})
        cases.append({"stacks": stacks, "cost": cost, "retained": retained, "energy": energy,
            "miracles": miracles, "seed": seed, "effective_cost": _effective_card_cost(state, card, retained_last_turn=retained), "results": results})
    return {"schema_version": 1, "reference": f"actual {power.key}; _effective_card_cost and all legal PlayCard choices; deferred stacks activated by END_TURN, timing tested separately", "cases": cases}


if __name__ == "__main__":
    import argparse
    import importlib
    parser = argparse.ArgumentParser()
    parser.add_argument("--discounts", action="store_true")
    parser.add_argument("--power", choices=("establishment",))
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    power = importlib.import_module(f"spire_rl.game.content.board_game.powers.{args.power}").POWER if args.power else None
    data = discount_fixtures(power) if args.discounts or power else fixtures()
    default = f"{args.power}_power" if power else "card_discounts" if args.discounts else "retain"
    destination = args.output or Path(__file__).resolve().parents[1] / f"elixir/test/fixtures/{default}.json"
    destination.write_text(json.dumps(data, separators=(",", ":")) + "\n")
