"""Actual Outmaneuver plays with Retain memory captured before leaving hand."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.outmaneuver import CARD, UPGRADED


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for retained, energy in product((False, True), (0, 4, 6)):
            state = new_game(deck=(), cards={card.key: card}, enemy_hp=20, enemy_attack=0)
            state.hand, state.energy = [card.key], energy
            state.retained_hand_indices = {0} if retained else set()
            after = step(state, PlayCard(0))
            cases.append({"key": card.key, "retained": retained, "energy": energy,
                          "after_energy": after.energy, "hand": after.hand, "discard": after.discard_pile,
                          "retained_indices": sorted(after.retained_hand_indices)})
    return {"schema_version": 1, "reference": "cards.outmaneuver; step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/outmaneuver.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
