"""Actual Empty Mind plays; draw before Neutral, with draw restriction and empty piles."""
import json
from itertools import product
from pathlib import Path

from spire_rl.game import CardDefinition, PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.empty_mind import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures(cards=(CARD, UPGRADED), reference="cards.empty_mind", draw_keys=("a", "b", "c")):
    cases = []
    for card, stance, energy, blocked, empty, seed in product(
        cards, Stance, (0, 1, 6), (False, True), (False, True), (0, 42)
    ):
        definitions = {key: CardDefinition(key, 0, ()) for key in draw_keys}
        definitions[card.key] = card
        state = new_game(deck=(), cards=definitions, player_hp=10, enemy_hp=40, enemy_attack=0)
        state.hand, state.energy, state.stance = [card.key], energy, stance
        state.draw_pile = [] if empty else list(draw_keys)
        state.no_draw, state.rng = blocked, RNG(seed)
        played = PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0)) if played else state
        cases.append({"key": card.key, "stance": stance.name.lower(), "energy": energy,
                      "blocked": blocked, "empty": empty, "seed": seed, "played": played,
                      "after": {"stance": after.stance.name.lower(), "energy": after.energy,
                                "changed": after.stance_changed_this_turn,
                                "hand": after.hand, "draw": after.draw_pile,
                                "discard": after.discard_pile, "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": f"{reference}; legal_actions and step/PlayCard",
            "classification": "python_catalog_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/empty_mind.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
