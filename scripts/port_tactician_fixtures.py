"""Tactician manual-discard self-Exhaust and Energy outcomes."""
import json
from pathlib import Path
from spire_rl.game import CardDefinition, new_game
from spire_rl.game.content.board_game.cards.tactician import CARD, UPGRADED
from spire_rl.game.engine import _discard_chosen_hand


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for energy in (0, 3, 5, 6):
            idle = CardDefinition("idle", 0, ())
            state = new_game(deck=(), cards={card.key: card, "idle": idle}, enemy_hp=20, enemy_attack=0)
            state.hand, state.energy = [card.key, "idle"], energy
            _discard_chosen_hand(state, (0,))
            cases.append({"key": card.key, "energy": energy, "after_energy": state.energy,
                          "hand": state.hand, "discard": state.discard_pile, "exhaust": state.exhaust_pile})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.tactician and engine._discard_chosen_hand", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/tactician.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
