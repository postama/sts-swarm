"""Actual Skewer plays across X choices, modifiers, Block and zero-hit cleanup."""
import itertools
import json
from pathlib import Path
from spire_rl.game import PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.skewer import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, energy, modifiers, block, seed in itertools.product(
        (CARD, UPGRADED), (0, 2, 6), ((0, 0, 0), (2, 1, 0), (2, 0, 1), (8, 1, 1)), (0, 3), (0, 42)
    ):
        state = new_game(deck=(), cards={card.key: card}, enemy_hp=200, enemy_attack=0)
        state.hand, state.energy, state.rng = [card.key], energy, RNG(seed)
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block = block
        state.stance = Stance.WRATH if modifiers[0] == 8 else Stance.NEUTRAL
        outcomes = []
        for action in legal_actions(state):
            if not isinstance(action, PlayCard):
                continue
            after = step(state, action)
            outcomes.append({"x_energy": action.x_energy, "hp": after.enemy_hp,
                             "block": after.enemy_block, "weak": after.player_weak,
                             "vulnerable": after.enemy_vulnerable, "energy": after.energy,
                             "discard": after.discard_pile, "rng_state": after.rng.state})
        cases.append({"key": card.key, "energy": energy, "strength": modifiers[0],
                      "weak": modifiers[1], "vulnerable": modifiers[2], "stance": state.stance.name.lower(),
                      "block": block, "seed": seed, "outcomes": outcomes})
    return {"schema_version": 1, "reference": "actual Skewer CARD/UPGRADED; every legal X payment",
            "classification": "python_hit_group_and_zero_hit_status_parity", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/skewer.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
