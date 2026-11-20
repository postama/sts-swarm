"""Actual retained/fresh Windmill Strike plays with ordinary hit modifiers."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.windmill_strike import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, retained, strength, weak, vulnerable, block, seed in product(
            (CARD, UPGRADED), (False, True), (0, 2), (0, 1), (0, 1), (0, 3), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy = [card.key], 2
        state.retained_hand_indices = {0} if retained else set()
        state.player_strength, state.player_weak = strength, weak
        state.enemy_vulnerable, state.enemy_block, state.rng = vulnerable, block, RNG(seed)
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "retained": retained, "strength": strength, "weak": weak,
                      "vulnerable": vulnerable, "block": block, "seed": seed,
                      "after": {"hp": after.enemy_hp, "block": after.enemy_block,
                                "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                                "energy": after.energy, "hand": after.hand,
                                "discard": after.discard_pile, "retained": sorted(after.retained_hand_indices),
                                "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "cards.windmill_strike; legal_actions and step/PlayCard",
            "classification": "python_catalog_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/windmill_strike.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
