"""Actual Expertise plays around hand-size thresholds and draw-supply limits."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.expertise import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for held_count, draw_count, discard_count, blocked, seed in product((0, 5, 6, 7, 9), (0, 4), (0, 3), (False, True), (0, 42)):
            held = [f"held-{i}" for i in range(held_count)]
            draw = [f"draw-{i}" for i in range(draw_count)]
            discard = [f"discard-{i}" for i in range(discard_count)]
            cards = {key: CardDefinition(key, 0, ()) for key in held + draw + discard}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key] + held, draw, discard
            state.energy, state.no_draw, state.rng = 1, blocked, RNG(seed)
            state.retained_hand_indices = set(range(1, len(state.hand)))
            after = step(state, PlayCard(0))
            cases.append({"key": card.key, "held": held, "draw": draw, "discard": discard,
                          "blocked": blocked, "seed": seed,
                          "after": {"hand": after.hand, "draw": after.draw_pile, "discard": after.discard_pile,
                                    "energy": after.energy, "rng_state": after.rng.state,
                                    "retained": sorted(after.hand[i] for i in after.retained_hand_indices)}})
    return {"schema_version": 1, "reference": "cards.expertise; step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/expertise.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
