"""Actual Python Spot Weakness plays over all faces, absent roll and Strength cap."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.spot_weakness import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, face, strength, seed in product((CARD, UPGRADED), range(7), (0, 7, 8), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=40, enemy_attack=0)
        state.hand, state.energy, state.player_strength = [card.key], 1, strength
        state.enemy_roll, state.rng = face, RNG(seed)
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "face": face, "strength": strength, "seed": seed,
                      "after": {"strength": after.player_strength, "energy": after.energy,
                                "hand": after.hand, "discard": after.discard_pile,
                                "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "cards.spot_weakness; legal_actions and step/PlayCard",
            "classification": "python_catalog_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/spot_weakness.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
