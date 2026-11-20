"""Crescendo legal plays, public draws, draw restrictions and per-copy Retain."""
import json
from itertools import product
from pathlib import Path

from spire_rl.game import CardDefinition, PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.crescendo import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, stance, energy, retained, blocked, seed in product(
        (CARD, UPGRADED), Stance, (0, 1, 6), (False, True), (False, True), (0, 42)
    ):
        cards = {card.key: card, "a": CardDefinition("a", 0, ()), "b": CardDefinition("b", 0, ())}
        state = new_game(deck=(), cards=cards, player_hp=10,
                         enemy_hp=40, enemy_attack=0)
        state.hand, state.energy, state.stance = [card.key], energy, stance
        state.draw_pile = ["a", "b"]
        state.retained_hand_indices = {0} if retained else set()
        state.no_draw = blocked
        state.rng = RNG(seed)
        played = PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0)) if played else state
        cases.append({"key": card.key, "stance": stance.name.lower(), "energy": energy,
                      "retained": retained, "blocked": blocked, "seed": seed, "played": played,
                      "after": {"stance": after.stance.name.lower(), "energy": after.energy,
                                "changed": after.stance_changed_this_turn,
                                "hand": after.hand, "draw": after.draw_pile,
                                "exhaust": after.exhaust_pile,
                                "retained": [after.hand[i] for i in sorted(after.retained_hand_indices)],
                                "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "cards.crescendo; legal_actions and step/PlayCard",
            "classification": "python_catalog_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/crescendo.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
