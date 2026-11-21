"""Actual Deflect plays with raw Block values beside official cap expectations."""
import itertools
import json
from pathlib import Path
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.deflect import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, shivs, block, seed in itertools.product((CARD, UPGRADED), (0, 1, 5), (0, 18, 19, 20), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, enemy_hp=100, enemy_attack=0)
        state.hand, state.shivs, state.energy, state.block, state.rng = [card.key], shivs, 0, block, RNG(seed)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "shivs": shivs, "block": block, "seed": seed,
            "after": {"block": min(20, after.block), "python_block": after.block,
                "energy": after.energy, "shivs": after.shivs, "cards": after.cards_played_this_turn,
                "attacks": after.attacks_played_this_turn, "hand": after.hand,
                "discard": after.discard_pile, "rng_state": after.rng.state},
            "classification": "official_block_cap_correction" if after.block > 20 else "python_catalog_parity"})
    return {"schema_version": 1, "reference": "actual Deflect CARD/UPGRADED; step/PlayCard", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/deflect.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
