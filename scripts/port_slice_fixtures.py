"""Actual Slice card plays with live held-Shiv conditional damage."""
import itertools
import json
from pathlib import Path
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.slice import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, shivs, strength, weak, vulnerable, block, seed in itertools.product((CARD, UPGRADED), (0, 1, 5), (0, 2), (0, 1), (0, 1), (0, 3), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, enemy_hp=100, enemy_attack=0)
        state.hand, state.shivs, state.energy, state.rng = [card.key], shivs, 0, RNG(seed)
        state.player_strength, state.player_weak, state.enemy_vulnerable, state.enemy_block = strength, weak, vulnerable, block
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "shivs": shivs, "strength": strength,
            "weak": weak, "vulnerable": vulnerable, "block": block, "seed": seed,
            "after": {"hp": after.enemy_hp, "block": after.enemy_block, "weak": after.player_weak,
                "vulnerable": after.enemy_vulnerable, "energy": after.energy, "shivs": after.shivs,
                "cards": after.cards_played_this_turn, "attacks": after.attacks_played_this_turn,
                "hand": after.hand, "discard": after.discard_pile, "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "actual Slice CARD/UPGRADED; step/PlayCard",
        "classification": "python_catalog_parity", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/slice.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
