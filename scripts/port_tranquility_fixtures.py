"""Actual Tranquility legal plays over every stance, costs and retained-copy memory."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.tranquility import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, stance, energy, retained, seed in product((CARD, UPGRADED), Stance, (0, 1, 6), (False, True), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=40, enemy_attack=0)
        state.hand, state.energy, state.stance = [card.key], energy, stance
        state.retained_hand_indices = {0} if retained else set()
        state.rng = RNG(seed)
        played = PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0)) if played else state
        cases.append({"key": card.key, "stance": stance.name.lower(), "energy": energy,
                      "retained": retained, "seed": seed, "played": played,
                      "after": {"stance": after.stance.name.lower(), "energy": after.energy,
                                "changed": after.stance_changed_this_turn,
                                "hand": after.hand, "exhaust": after.exhaust_pile,
                                "retained": [after.hand[i] for i in sorted(after.retained_hand_indices)],
                                "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "cards.tranquility; legal_actions and step/PlayCard",
            "classification": "python_catalog_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/tranquility.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
