"""Actual Mind Blast plays over mixed physical hands and ordinary hit modifiers."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.mind_blast import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    kinds = (CardKind.ATTACK, CardKind.SKILL, CardKind.POWER, CardKind.STATUS, CardKind.CURSE)
    for card, count, strength, weak, vulnerable, block, seed in product(
            (CARD, UPGRADED), (0, 1, 4, 12), (0, 2), (0, 1), (0, 1), (0, 3), (0, 42)):
        held = [{"copy": f"held-{i}", "kind": kinds[i % len(kinds)].name.lower()} for i in range(count)]
        cards = {entry["copy"]: CardDefinition(entry["copy"], 0, (), card_kind=kinds[i % len(kinds)],
                 power=kinds[i % len(kinds)] == CardKind.POWER) for i, entry in enumerate(held)}
        cards[card.key], cards["hidden"] = card, CardDefinition("hidden", 0, ())
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand, state.draw_pile, state.energy = [card.key] + [entry["copy"] for entry in held], ["hidden"], 2
        state.player_strength, state.player_weak = strength, weak
        state.enemy_vulnerable, state.enemy_block, state.rng = vulnerable, block, RNG(seed)
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "held": held, "strength": strength,
                      "weak": weak, "vulnerable": vulnerable, "block": block, "seed": seed,
                      "after": {"hp": after.enemy_hp, "block": after.enemy_block,
                                "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                                "energy": after.energy, "hand": after.hand, "draw": after.draw_pile,
                                "discard": after.discard_pile, "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "cards.mind_blast; legal_actions and step/PlayCard",
            "classification": "python_catalog_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/mind_blast.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
