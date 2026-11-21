"""Actual Third Eye plays, official Block-cap expectations and all Scry subset choices."""
import itertools
import json
from pathlib import Path

from spire_rl.game import CardDefinition, ChooseScryDiscards, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.third_eye import CARD, UPGRADED
from spire_rl.game.rng import RNG


def snapshot(state):
    return {"hand": state.hand, "draw": state.draw_pile, "discard": state.discard_pile,
            "revealed": state.pending_scry_cards, "energy": state.energy,
            "python_block": state.block, "block": min(20, state.block), "rng_state": state.rng.state}


def fixtures():
    cases = []
    for card, size, block, blocked, energy, seed in itertools.product(
        (CARD, UPGRADED), (0, 1, 3, 6), (0, 19, 20), (False, True), (0, 1), (0, 42)
    ):
        draw = [f"d{i}" for i in range(size)]
        cards = {key: CardDefinition(key, 0, ()) for key in draw + ["held", "old"]}
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=40, enemy_attack=0)
        state.hand, state.draw_pile, state.discard_pile = [card.key, "held"], draw, ["old"]
        state.block, state.no_draw, state.energy, state.rng = block, blocked, energy, RNG(seed)
        played = PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0)) if played else state
        actions = [a for a in legal_actions(after) if isinstance(a, ChooseScryDiscards)]
        results = [{"selected": [after.pending_scry_cards[i] for i in a.revealed_indices],
                    "after": snapshot(step(after, a))} for a in actions]
        if played and not actions:
            results = [{"selected": [], "after": snapshot(after)}]
        cases.append({"key": card.key, "draw": draw, "block": block, "blocked": blocked,
                      "energy": energy, "seed": seed, "played": played, "waiting": snapshot(after),
                      "results": results})
    return {"schema_version": 1, "reference": "cards.third_eye; actual PlayCard and ChooseScryDiscards",
            "classification": "python_catalog_parity_with_official_player_block_cap", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/third_eye.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
