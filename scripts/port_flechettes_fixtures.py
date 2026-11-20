"""Actual Flechettes plays over Skill counts and grouped hit modifiers."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.flechettes import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, skills, mixed, strength, weak, vulnerable, block, seed in product(
            (CARD, UPGRADED), (0, 1, 3), (False, True), (0, 2), (0, 1),
            (0, 1), (0, 3), (0, 42)):
        kinds = [CardKind.SKILL] * skills
        if mixed:
            kinds += [CardKind.ATTACK, CardKind.POWER, CardKind.STATUS, CardKind.CURSE]
        held = [{"copy": f"held-{i}", "kind": kind.name.lower()} for i, kind in enumerate(kinds)]
        cards = {entry["copy"]: CardDefinition(entry["copy"], 0, (), card_kind=kind,
                 power=kind == CardKind.POWER) for entry, kind in zip(held, kinds)}
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy = [card.key] + [entry["copy"] for entry in held], 1
        state.player_strength, state.player_weak = strength, weak
        state.enemy_vulnerable, state.enemy_block, state.rng = vulnerable, block, RNG(seed)
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "skills": skills, "held": held,
                      "strength": strength, "weak": weak, "vulnerable": vulnerable,
                      "block": block, "seed": seed,
                      "after": {"hp": after.enemy_hp, "block": after.enemy_block,
                                "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                                "energy": after.energy, "hand": after.hand,
                                "discard": after.discard_pile, "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "cards.flechettes; legal_actions and step/PlayCard",
            "classification": "python_catalog_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/flechettes.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
