"""Solo Sentinel catalog play and Exhaust comparisons."""
import json
from pathlib import Path

from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.sentinel import CARD, UPGRADED
from spire_rl.game.engine import _exhaust_card, _pop_hand


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for energy in (0, 1, 3, 5, 6):
            for operation in ("play", "exhaust"):
                state = new_game(deck=(), cards={card.key: card}, enemy_hp=20, enemy_attack=0)
                state.hand, state.energy, state.block = [card.key], energy, 4
                if operation == "play" and energy > 0:
                    state = step(state, PlayCard(0))
                elif operation == "exhaust":
                    _exhaust_card(state, _pop_hand(state, 0))
                cases.append({"key": card.key, "operation": operation, "energy": energy,
                              "after_energy": state.energy, "after_block": state.block,
                              "hand": state.hand, "discard": state.discard_pile,
                              "exhaust": state.exhaust_pile})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "source": "Pinned BGSentinel.java/Python; printed card check pending; solo only",
            "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/sentinel.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
