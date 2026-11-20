"""Actual solo Vigilance plays compare capped Block before Calm entry and up-front costs."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.vigilance import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures(cards=(CARD, UPGRADED), reference="cards.vigilance", energies=(1, 2, 6)):
    cases = []
    for card, stance, block, energy, seed in product(cards, Stance,
                                                   (0, 18, 19, 20), energies, (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=40, enemy_attack=0)
        state.hand, state.energy, state.block, state.stance = [card.key], energy, block, stance
        state.rng = RNG(seed)
        played = PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0)) if played else state
        cases.append({"key": card.key, "stance": stance.name.lower(), "block": block,
                      "energy": energy, "seed": seed, "played": played,
                      "after": {"python_block": after.block, "block": min(20, after.block),
                                "stance": after.stance.name.lower(), "changed": after.stance_changed_this_turn,
                                "energy": after.energy, "hand": after.hand, "discard": after.discard_pile,
                                "rng_state": after.rng.state},
                      "classification": "official_block_cap_correction" if after.block > 20 else "python_catalog_parity"})
    return {"schema_version": 1, "reference": f"{reference}; legal_actions and step/PlayCard (solo)", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/vigilance.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
