"""Actual Fiend Fire plays with whole-hand Exhaust and grouped damage."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.fiend_fire import CARD, UPGRADED


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for count, strength, weak, vulnerable, block in product((0, 1, 3), (0, 2), (0, 1), (0, 1), (0, 3)):
            hand = [f"held-{i}" for i in range(count)]
            cards = {key: CardDefinition(key, 0, ()) for key in hand}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
            state.hand, state.energy = [card.key] + hand, 2
            state.retained_hand_indices = set(range(1, len(state.hand)))
            state.player_strength, state.player_weak = strength, weak
            state.enemy_vulnerable, state.enemy_block = vulnerable, block
            after = step(state, PlayCard(0))
            cases.append({"key": card.key, "hand": hand, "count": count, "strength": strength, "weak": weak,
                          "vulnerable": vulnerable, "block": block,
                          "after": {"hp": after.enemy_hp, "block": after.enemy_block,
                                    "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                                    "energy": after.energy, "hand": after.hand, "exhaust": after.exhaust_pile,
                                    "discard": after.discard_pile, "exhausted": len(after.exhaust_pile)}})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": "cards.fiend_fire and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/fiend_fire.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
