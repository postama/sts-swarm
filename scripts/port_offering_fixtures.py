"""Offering nonlethal reference replays and preserved lethal-program discrepancy."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.offering import CARD, UPGRADED
from spire_rl.game.rng import RNG


def observed(state):
    return {"hp": state.player_hp, "block": state.block, "energy": state.energy,
            "hand": state.hand, "draw": state.draw_pile, "discard": state.discard_pile,
            "exhaust": state.exhaust_pile, "rng_state": state.rng.state}


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for hp, energy, block, draw_count, blocked, seed in product((2, 10), (0, 5, 6), (0, 4), (0, 4), (False, True), (0, 42)):
            draw = [f"draw-{i}" for i in range(draw_count)]
            cards = {key: CardDefinition(key, 0, ()) for key in draw + ["held", "a", "b"]}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, player_hp=hp, player_max_hp=10, enemy_hp=20, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key, "held"], draw, ["a", "b"]
            state.energy, state.block, state.no_draw, state.rng = energy, block, blocked, RNG(seed)
            after = step(state, PlayCard(0))
            cases.append({"key": card.key, "hp": hp, "energy": energy, "block": block,
                          "draw": draw, "blocked": blocked, "seed": seed, "after": observed(after)})
    cards = {key: CardDefinition(key, 0, ()) for key in ("held", "a", "b")}
    cards[CARD.key] = CARD
    state = new_game(deck=(), cards=cards, player_hp=1, player_max_hp=10, enemy_hp=20, enemy_attack=0)
    state.hand, state.draw_pile, state.discard_pile = [CARD.key, "held"], ["a"], ["b"]
    state.energy, state.block = 0, 4
    return {"schema_version": 1, "reference": "cards.offering; step/PlayCard", "cases": cases,
            "lethal_python": observed(step(state, PlayCard(0))),
            "correction": "stop printed Energy/draw program on immediate defeat; retain cleanup"}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/offering.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
