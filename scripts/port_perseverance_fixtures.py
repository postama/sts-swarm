"""Actual Perseverance plays retain separate conditional Block grants and raw cap overflow."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.perseverance import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, retained, block, seed in product((CARD, UPGRADED), (False, True), (0, 16, 17, 18, 19, 20), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=40, enemy_attack=0)
        state.hand, state.energy, state.block = [card.key], 3, block
        state.retained_hand_indices = {0} if retained else set()
        state.rng = RNG(seed)
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "retained": retained, "block": block, "seed": seed,
                      "after": {"python_block": after.block, "block": min(20, after.block),
                                "energy": after.energy, "hand": after.hand, "discard": after.discard_pile,
                                "retained": sorted(after.retained_hand_indices), "rng_state": after.rng.state},
                      "classification": "official_block_cap_correction" if after.block > 20 else "python_catalog_parity"})
    return {"schema_version": 1, "reference": "cards.perseverance; legal_actions and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/perseverance.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
