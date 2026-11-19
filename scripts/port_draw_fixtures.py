"""Draw primitive parity via Python's draw helper, with no card triggers."""
import json
from pathlib import Path

from spire_rl.game import CardDefinition, new_game
from spire_rl.game.engine import _draw
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    cards = {key: CardDefinition(key, 0, ()) for key in ("a", "b", "c", "d")}
    for seed in (0, 42, -1):
        for draw, discard in (([], []), (["a", "b"], ["c", "d"]), ([], ["a", "b", "c"])):
            for count in (0, 1, 3, 8):
                state = new_game(deck=("a",), cards=cards, enemy_attack=0, hand_size=1)
                state.hand = []
                state.draw_pile = list(draw)
                state.discard_pile = list(discard)
                state.rng = RNG(seed)
                drawn = _draw(state, count)
                cases.append({"seed": seed, "draw": draw, "discard": discard, "count": count,
                              "cards": list(drawn), "after_draw": state.draw_pile,
                              "after_discard": state.discard_pile, "after_hand": state.hand,
                              "rng_state": state.rng.state})
    return {"schema_version": 1, "reference": "game.engine._draw (without triggers)", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/draw.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
