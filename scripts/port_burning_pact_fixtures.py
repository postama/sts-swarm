"""Actual Burning Pact legal selections and draw results without triggered Powers."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.burning_pact import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for count, draw_count, blocked, seed in product((0, 1, 2), (0, 1, 4), (False, True), (0, 42)):
            hand = [f"held-{i}" for i in range(count)]
            draw = [f"draw-{i}" for i in range(draw_count)]
            cards = {key: CardDefinition(key, 0, ()) for key in hand + draw + ["old-discard"]}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key] + hand, draw, ["old-discard"]
            state.energy, state.no_draw, state.rng = 1, blocked, RNG(seed)
            state.retained_hand_indices = set(range(1, len(state.hand)))
            actions = [a for a in legal_actions(state) if isinstance(a, PlayCard) and a.hand_index == 0]
            results = []
            for action in actions:
                after = step(state, action)
                results.append({"selected": [hand[i] for i in action.hand_indices],
                                "hand": after.hand, "draw": after.draw_pile, "discard": after.discard_pile,
                                "exhaust": after.exhaust_pile, "energy": after.energy, "rng_state": after.rng.state,
                                "retained": sorted(after.hand[i] for i in after.retained_hand_indices)})
            cases.append({"key": card.key, "hand": hand, "draw": draw, "blocked": blocked,
                          "seed": seed, "results": results})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.burning_pact; legal_actions and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/burning_pact.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
