"""Reflex manual-discard draws, including recycling itself and exact RNG."""
import json
from pathlib import Path
from spire_rl.game import CardDefinition, new_game
from spire_rl.game.content.board_game.cards.reflex import CARD, UPGRADED
from spire_rl.game.engine import _discard_chosen_hand
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for count in (0, 1, 4):
            for seed in (0, 42):
                draw = [str(i) for i in range(count)]
                discard = ["old-a", "old-b"]
                cards = {key: CardDefinition(key, 0, ()) for key in ["idle"] + draw + discard}
                cards[card.key] = card
                state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
                state.hand, state.draw_pile, state.rng = [card.key, "idle"], list(draw), RNG(seed)
                state.discard_pile = list(discard)
                _discard_chosen_hand(state, (0,))
                cases.append({"key": card.key, "draw": draw, "before_discard": discard, "seed": seed,
                              "hand": state.hand, "after_draw": state.draw_pile,
                              "discard": state.discard_pile, "rng_state": state.rng.state})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.reflex and engine._discard_chosen_hand", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/reflex.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
