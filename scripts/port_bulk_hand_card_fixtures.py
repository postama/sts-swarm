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
                                "power_stacks": after.power_stacks,
                                "manual_discards": after.cards_discarded_this_turn,
                                "retained": sorted(after.hand[i] for i in after.retained_hand_indices),
                                "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": f"actual cards.{name}; step/PlayCard, typed mixed-cost hands and controlled RNG", "cases": cases}


def draw_exhaust_fixtures():
    """Actual draw-pile Exhaust for distinct physical probe IDs and existing destinations."""
    from spire_rl.game import Effect, EffectType, Target
    from spire_rl.game.engine import _resolve
    cases = []
    for draw, previous, seed in itertools.product(((), ("a",), ("a", "b"), ("b", "a"), ("a", "b", "c", "d")), ((), ("old",)), (0, 42)):
        cards = {key: CardDefinition(key, 0, ()) for key in (*draw, *previous, "held")}
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand, state.draw_pile, state.exhaust_pile = ["held"], list(draw), list(previous)
        state.rng = RNG(seed)
        _resolve(state, Effect(EffectType.EXHAUST_DRAW_PILE, 0, Target.SELF))
        cases.append({"draw": draw, "previous": previous, "seed": seed,
            "after": {"draw": state.draw_pile, "exhaust": state.exhaust_pile, "hand": state.hand, "rng_state": state.rng.state}})
    return {"schema_version": 1, "reference": "actual EXHAUST_DRAW_PILE and _exhaust_card; distinct probe IDs, top-first order, no callbacks", "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("card", nargs="?")
    parser.add_argument("--draw-exhaust", action="store_true")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if bool(args.card) == args.draw_exhaust:
        parser.error("select a card or --draw-exhaust")
    data = draw_exhaust_fixtures() if args.draw_exhaust else fixtures(args.card)
    args.output.write_text(json.dumps(data, separators=(",", ":")) + "\n")
