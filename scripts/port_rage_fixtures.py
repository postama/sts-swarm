"""Actual Python Rage plays over Attack counts and separately granted Block."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.rage import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card, count, mixed, block, seed in product((CARD, UPGRADED), (0, 1, 3, 5),
                                                 (False, True), (0, 18, 20), (0, 42)):
        kinds = [CardKind.ATTACK] * count
        if mixed:
            kinds += [CardKind.SKILL, CardKind.POWER, CardKind.STATUS, CardKind.CURSE]
        held = [{"copy": f"held-{i}", "kind": kind.name.lower()} for i, kind in enumerate(kinds)]
        cards = {entry["copy"]: CardDefinition(entry["copy"], 0, (), card_kind=kind,
                 power=kind == CardKind.POWER) for entry, kind in zip(held, kinds)}
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=40, enemy_attack=0)
        state.hand, state.energy, state.block = [card.key] + [entry["copy"] for entry in held], 3, block
        state.rng = RNG(seed)
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "attacks": count, "held": held, "block": block, "seed": seed,
                      "after": {"python_block": after.block, "block": min(20, after.block),
                                "energy": after.energy, "hand": after.hand,
                                "discard": after.discard_pile, "rng_state": after.rng.state},
                      "classification": "official_block_cap_correction" if after.block > 20 else "python_catalog_parity"})
    return {"schema_version": 1, "reference": "cards.rage; legal_actions and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/rage.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
