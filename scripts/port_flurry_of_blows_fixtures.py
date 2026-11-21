"""Actual Flurry of Blows plays over public stance-change history and multi-hit modifiers."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.flurry_of_blows import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, stance, changed, modifiers, block, energy, seed in product(
        (CARD, UPGRADED), Stance, (False, True),
        ((0, 0, 0), (8, 0, 1), (2, 1, 1), (0, 1, 0)), (0, 3), (0, 3), (0, 42)
    ):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.stance, state.stance_changed_this_turn = [card.key], stance, changed
        state.energy, state.rng = energy, RNG(seed)
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block = block
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "stance": stance.name.lower(), "changed": changed,
                      "strength": modifiers[0], "weak": modifiers[1], "vulnerable": modifiers[2],
                      "block": block, "energy": energy, "seed": seed,
                      "after": {"hp": after.enemy_hp, "block": after.enemy_block,
                                "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                                "energy": after.energy, "hand": after.hand, "discard": after.discard_pile,
                                "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "cards.flurry_of_blows; legal_actions and step/PlayCard",
            "history_setup": "paired boolean/count fixture; full turn transitions verified separately", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/flurry_of_blows.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
