"""Actual Rampage choices and live Exhaust-count damage through the Python catalog."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.rampage import CARD, UPGRADED


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for exhausted, held_count, modifiers, block in product((0, 2, 5), (0, 1, 2), ((0, 0, 0), (2, 0, 1), (1, 1, 0), (1, 1, 1)), (0, 3)):
            held = [f"held-{i}" for i in range(held_count)]
            pile = [f"exhaust-{i}" for i in range(exhausted)]
            cards = {key: CardDefinition(key, 0, ()) for key in held + pile}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=40, enemy_attack=0)
            state.hand, state.exhaust_pile, state.energy = [card.key] + held, pile, 1
            state.retained_hand_indices = set(range(1, len(state.hand)))
            strength, weak, vulnerable = modifiers
            state.player_strength, state.player_weak = strength, weak
            state.enemy_vulnerable, state.enemy_block = vulnerable, block
            results = []
            for action in legal_actions(state):
                if isinstance(action, PlayCard) and action.hand_index == 0:
                    after = step(state, action)
                    results.append({"selected": [held[i] for i in action.hand_indices], "hp": after.enemy_hp,
                        "block": after.enemy_block, "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                        "energy": after.energy, "hand": after.hand, "discard": after.discard_pile,
                        "exhaust": after.exhaust_pile,
                        "retained": sorted(after.hand[i] for i in after.retained_hand_indices)})
            cases.append({"key": card.key, "held": held, "exhaust": pile, "strength": strength,
                          "weak": weak, "vulnerable": vulnerable, "block": block, "results": results})
    return {"schema_version": 1, "reference": "cards.rampage; legal_actions and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/rampage.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
