"""Actual Sands of Time plays separate the Retain trait from prior-turn memory."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.sands_of_time import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    kinds = (CardKind.ATTACK, CardKind.SKILL, CardKind.POWER)
    for card, count, memory, modifiers, block, seed in product(
            (CARD, UPGRADED), (0, 1, 3), (False, True),
            ((0, 0, 0), (2, 0, 1), (2, 1, 1), (0, 1, 0)), (0, 3), (0, 42)):
        held = [{"copy": f"held-{i}", "kind": kinds[i % len(kinds)].name.lower(), "retain": True}
                for i in range(count)] + [{"copy": "normal", "kind": "skill", "retain": False}]
        cards = {entry["copy"]: CardDefinition(entry["copy"], 0, (), card_kind=kinds[i % len(kinds)]
                 if i < count else CardKind.SKILL, power=i < count and kinds[i % len(kinds)] == CardKind.POWER,
                 retain=entry["retain"]) for i, entry in enumerate(held)}
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy = [card.key] + [entry["copy"] for entry in held], 2
        state.retained_hand_indices = set(range(len(state.hand))) if memory else set()
        strength, weak, vulnerable = modifiers
        state.player_strength, state.player_weak = strength, weak
        state.enemy_vulnerable, state.enemy_block, state.rng = vulnerable, block, RNG(seed)
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "held": held, "memory": memory, "count": count,
                      "strength": strength, "weak": weak, "vulnerable": vulnerable,
                      "block": block, "seed": seed,
                      "after": {"hp": after.enemy_hp, "block": after.enemy_block,
                                "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                                "energy": after.energy, "hand": after.hand, "discard": after.discard_pile,
                                "retained": [after.hand[i] for i in sorted(after.retained_hand_indices)],
                                "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "cards.sands_of_time; legal_actions and step/PlayCard",
            "classification": "python_catalog_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/sands_of_time.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
