"""Sever Soul legal Exhaust subsets after a hit, retaining lethal reference results."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.sever_soul import CARD, UPGRADED


def result(after):
    return {"hand": after.hand, "discard": after.discard_pile, "exhaust": after.exhaust_pile,
            "energy": after.energy, "hp": after.enemy_hp, "block": after.enemy_block,
            "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
            "retained": sorted(after.hand[i] for i in after.retained_hand_indices)}


def fixtures():
    cases, lethal = [], []
    for card in (CARD, UPGRADED):
        for count, strength, weak, vulnerable, block in product((0, 1, 3), (0, 2), (0, 1), (0, 1), (0, 3)):
            held = [f"held-{i}" for i in range(count)]
            cards = {key: CardDefinition(key, 0, ()) for key in held}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=40, enemy_attack=0)
            state.hand, state.energy = [card.key] + held, 2
            state.retained_hand_indices = set(range(1, len(state.hand)))
            state.player_strength, state.player_weak = strength, weak
            state.enemy_vulnerable, state.enemy_block = vulnerable, block
            results = []
            for action in legal_actions(state):
                if isinstance(action, PlayCard) and action.hand_index == 0:
                    results.append({"selected": [held[i] for i in action.hand_indices], "after": result(step(state, action))})
            cases.append({"key": card.key, "held": held, "strength": strength, "weak": weak,
                          "vulnerable": vulnerable, "block": block, "results": results})
        state = new_game(deck=(), cards={card.key: card, "held": CardDefinition("held", 0, ())}, enemy_hp=1, enemy_attack=0)
        state.hand, state.energy = [card.key, "held"], 2
        action = next(a for a in legal_actions(state) if isinstance(a, PlayCard) and a.hand_index == 0)
        lethal.append({"key": card.key, "python": result(step(state, action)),
                       "correction": "immediate victory skips the later Exhaust selection"})
    return {"schema_version": 1, "reference": "cards.sever_soul; legal_actions and step/PlayCard", "cases": cases, "lethal": lethal}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/sever_soul.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
