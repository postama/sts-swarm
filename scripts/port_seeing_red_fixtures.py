"""Actual Seeing Red affordability, reward and Exhaust from the Python catalog."""
import json
from pathlib import Path
from spire_rl.game import PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.seeing_red import CARD, UPGRADED


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for energy in (0, 1, 5, 6):
            state = new_game(deck=(), cards={card.key: card}, enemy_hp=20, enemy_attack=0)
            state.hand, state.energy = [card.key], energy
            played = PlayCard(0) in legal_actions(state)
            after = step(state, PlayCard(0)) if played else state
            cases.append({"key": card.key, "energy": energy, "played": played,
                          "after_energy": after.energy, "hand": after.hand,
                          "exhaust": after.exhaust_pile, "discard": after.discard_pile})
    return {"schema_version": 1, "reference": "cards.seeing_red; legal_actions and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/seeing_red.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
