"""True Grit legal choices and outcomes from the actual Python catalog."""
import json
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.true_grit import CARD, UPGRADED


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for count in (0, 1, 2):
            for energy in (0, 1, 3):
                for block in (0, 19):
                    hand = [str(i) for i in range(count)]
                    cards = {key: CardDefinition(key, 0, ()) for key in hand}
                    cards[card.key] = card
                    state = new_game(deck=(), cards=cards, enemy_hp=20, enemy_attack=0)
                    state.hand = [card.key] + hand
                    state.energy, state.block = energy, block
                    actions = [a for a in legal_actions(state) if isinstance(a, PlayCard) and a.hand_index == 0]
                    results = []
                    for action in actions:
                        after = step(state, action)
                        results.append({"selected": [hand[i] for i in action.hand_indices],
                                        "hand": after.hand, "discard": after.discard_pile,
                                        "exhaust": after.exhaust_pile, "energy": after.energy,
                                        "python_block": after.block, "block": min(20, after.block),
                                        "classification": "official_block_cap_correction" if after.block > 20 else "python_parity"})
                    cases.append({"key": card.key, "hand": hand, "energy": energy, "block": block, "results": results})
    return {"schema_version": 1, "reference": "cards.true_grit; legal_actions and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/true_grit.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
