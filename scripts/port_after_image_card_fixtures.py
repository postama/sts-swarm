"""After Image card costs, physical placement and once-per-discard-action stacks."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.after_image import CARD, UPGRADED
from spire_rl.game.engine import _discard_chosen_hand


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for copies, count in product((1, 2), (0, 1, 2)):
            cards = {key: CardDefinition(key, 0, ()) for key in ("a", "b")}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.hand, state.energy, state.block = [card.key] * copies + ["a", "b"], 3, 0
            for _ in range(copies):
                state = step(state, PlayCard(0))
            before_block = state.block
            _discard_chosen_hand(state, tuple(range(count)))
            cases.append({"key": card.key, "copies": copies, "selected": ["a", "b"][:count],
                          "energy": state.energy, "before_block": before_block, "block": state.block,
                          "power_count": len(state.active_powers), "stacks": state.power_stacks["BoardGame:BGAfterImagePower"],
                          "hand": state.hand, "discard": state.discard_pile})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.after_image; PlayCard then _discard_chosen_hand", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/after_image_card.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
