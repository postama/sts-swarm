"""Fixed-intent multi-turn replays for the implemented combat core."""
import json
from pathlib import Path

from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Target, legal_actions, new_game, step)
from spire_rl.game.definitions import EnemyMove

DECK = ("hit", "block", "draw", "idle", "locked", "heal")
CARDS = {
    "hit": CardDefinition("hit", 1, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),), card_kind=CardKind.ATTACK),
    "block": CardDefinition("block", 1, (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),), card_kind=CardKind.SKILL),
    "draw": CardDefinition("draw", 1, (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),), card_kind=CardKind.SKILL),
    "idle": CardDefinition("idle", 0, (), card_kind=CardKind.SKILL),
    "locked": CardDefinition("locked", 0, (), card_kind=CardKind.CURSE, playable=False),
    "heal": CardDefinition("heal", 1, (Effect(EffectType.HEAL, 1, Target.SELF),), card_kind=CardKind.SKILL),
}


def actions(state):
    return [{"op": "play", "copy": state.hand[action.hand_index],
             "target": "enemy" if state.hand[action.hand_index] == "hit" else None}
            if isinstance(action, PlayCard) else {"op": "end_turn"}
            for action in legal_actions(state)]


def snapshot(state):
    return {"turn": state.turn, "hp": state.player_hp, "block": state.block, "energy": state.energy,
            "enemy_hp": state.enemy_hp, "enemy_block": state.enemy_block,
            "hand": list(state.hand), "draw": list(state.draw_pile), "discard": list(state.discard_pile),
            "exhaust": list(state.exhaust_pile), "powers": list(state.active_powers),
            "rng_state": state.rng.state, "die_face": state.enemy_roll,
            "die_locked": state.die_roll_locked, "winner": state.winner, "legal": actions(state)}


def fixtures():
    cases = []
    for seed in (0, 1, 42):
        for hp in (3, 10):
            # Python skips rolls for fixed enemies. An identical action on all six
            # faces explicitly couples its RNG to the official once-per-round roll.
            enemy = EnemyDefinition("fixed-roll-coupling", 12, 0, moves=(
                EnemyMove("hit", (1, 2, 3, 4, 5, 6), (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),))
            state = new_game(deck=DECK, cards=CARDS, hand_size=3, player_hp=hp,
                             player_max_hp=10, enemy=enemy, seed=seed)
            initial = snapshot(state)
            steps = []
            for _ in range(4):
                for _ in range(2):
                    plays = [action for action in legal_actions(state) if isinstance(action, PlayCard)]
                    if not plays:
                        break
                    action = plays[0]
                    choice = {"op": "play", "copy": state.hand[action.hand_index],
                              "target": "enemy" if state.hand[action.hand_index] == "hit" else None}
                    state = step(state, action)
                    steps.append({"action": choice, "after": snapshot(state)})
                if state.terminal:
                    break
                state = step(state, EndTurn())
                steps.append({"action": {"op": "end_turn"}, "after": snapshot(state)})
                if state.terminal:
                    break
            cases.append({"seed": seed, "hp": hp, "deck": DECK, "initial": initial, "steps": steps})
    return {"schema_version": 1, "classification": "python_parity_with_explicit_roll_coupling",
            "coupling": "Identical enemy actions on all six faces make Python consume the official shared roll", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/combat.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")


def reset_fixtures(*, blocks=(0, 1, 5, 19, 20)):
    """Shared turn-reset boundary with persistent Block retention; before draws/RNG."""
    from itertools import product
    from unittest.mock import patch
    from spire_rl.game.engine import _start_turn
    from spire_rl.game.rng import RNG
    cases = []
    for block, energy, retain, draw_blocked, seed in product(blocks, (0, 6), (False, True), (False, True), (0, 42)):
        state = new_game(deck=(), cards={}, enemy_hp=100, enemy_attack=0)
        state.block, state.energy = block, energy
        state.player_barricade, state.no_draw, state.rng = retain, draw_blocked, RNG(seed)
        with patch('spire_rl.game.engine._complete_start_turn'):
            _start_turn(state)
        cases.append({'block': block, 'energy': energy, 'retain': retain, 'draw_blocked': draw_blocked, 'seed': seed,
                      'after': {'block': state.block, 'energy': state.energy, 'draw_blocked': state.no_draw, 'rng_state': state.rng.state}})
    return {'schema_version': 1, 'reference': 'engine._start_turn before _complete_start_turn; persistent player_barricade flag', 'cases': cases}
