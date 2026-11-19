"""Headbutt actual catalog hits and discard-to-draw-top selections."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.headbutt import CARD, UPGRADED


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for strength, weak, vulnerable, count in product((0, 2), (0, 1), (0, 1), (0, 2)):
            discard = [f"discard-{i}" for i in range(count)]
            other = ["idle-hand", "hidden-a", "hidden-b"] + discard
            cards = {key: CardDefinition(key, 0, ()) for key in other}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=40, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key, "idle-hand"], ["hidden-a", "hidden-b"], list(discard)
            state.energy, state.player_strength, state.player_weak = 3, strength, weak
            state.enemy_vulnerable, state.enemy_block = vulnerable, 2
            actions = [a for a in legal_actions(state) if isinstance(a, PlayCard) and a.hand_index == 0]
            results = []
            for action in actions:
                after = step(state, action)
                results.append({"selected": [discard[action.discard_index]] if action.discard_index is not None else [],
                                "hp": after.enemy_hp, "enemy_block": after.enemy_block, "vulnerable": after.enemy_vulnerable,
                                "weak": after.player_weak, "hand": after.hand, "draw": after.draw_pile,
                                "discard": after.discard_pile, "energy": after.energy})
            cases.append({"key": card.key, "strength": strength, "weak": weak, "vulnerable": vulnerable,
                          "before_discard": discard, "results": results})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.headbutt; legal_actions and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/headbutt.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
