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


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/retain.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
