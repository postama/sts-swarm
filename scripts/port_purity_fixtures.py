"""All Purity choices for both limits, including empty choices and oversized hands."""
import json
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.purity import CARD, UPGRADED


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for count in (0, 1, 3, 6):
            held = [f"held-{i}" for i in range(count)]
            cards = {key: CardDefinition(key, 0, ()) for key in held}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
            state.hand, state.energy = [card.key] + held, 0
            state.retained_hand_indices = set(range(1, len(state.hand)))
            results = []
            for action in legal_actions(state):
                if not isinstance(action, PlayCard) or action.hand_index != 0:
                    continue
                after = step(state, action)
                results.append({"selected": [held[i] for i in action.hand_indices], "hand": after.hand,
                                "discard": after.discard_pile, "exhaust": after.exhaust_pile,
                                "energy": after.energy,
                                "retained": sorted(after.hand[i] for i in after.retained_hand_indices)})
            cases.append({"key": card.key, "held": held, "results": results})
    return {"schema_version": 1, "reference": "cards.purity; legal_actions and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/purity.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
