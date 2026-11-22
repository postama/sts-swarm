"""Parameterized actual cards that move a filtered hand, draw, and change resources."""
import argparse
import importlib
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, new_game, step
from spire_rl.game.rng import RNG


def fixtures(name):
    module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
    cases = []
    costs = {"keep": 2, "low": 0, "high": 3, "x": -1, "remembered": 1, "tie": 1}
    hands = ((), ("keep",), ("low", "high", "x"), ("keep", "low", "remembered", "x", "tie"))
    for card, held, draw_count, blocked, seed, energy in itertools.product(
            (module.CARD, module.UPGRADED), hands, (0, 3, 6), (False, True), (0, 42), (3, 6)):
        draw = [f"draw-{i}" for i in range(draw_count)]
        cards = {key: CardDefinition(key, costs.get(key, 0), (), retain=key == "keep") for key in list(held) + draw + ["discard"]}
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0, player_hp=10)
        state.hand, state.draw_pile, state.discard_pile = [card.key] + list(held), list(draw), ["discard"]
        state.energy, state.no_draw, state.rng = energy, blocked, RNG(seed)
        state.retained_hand_indices = {i for i, key in enumerate(state.hand) if key == "remembered"}
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "held": list(held), "costs": {k: costs[k] for k in held},
                      "draw": draw, "blocked": blocked, "seed": seed, "energy": energy,
                      "after": {"hand": after.hand, "draw": after.draw_pile, "discard": after.discard_pile,
                                "exhaust": after.exhaust_pile, "energy": after.energy,
                                "manual_discards": after.cards_discarded_this_turn,
                                "retained": sorted(after.hand[i] for i in after.retained_hand_indices),
                                "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": f"actual cards.{name}; step/PlayCard, typed mixed-cost hands and controlled RNG", "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("card")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.write_text(json.dumps(fixtures(args.card), separators=(",", ":")) + "\n")
