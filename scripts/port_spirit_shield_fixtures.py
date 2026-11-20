"""Actual Spirit Shield plays over mixed hands, individual Block grants and cap corrections."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, CardKind, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.spirit_shield import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    kinds = (CardKind.ATTACK, CardKind.SKILL, CardKind.POWER, CardKind.STATUS, CardKind.CURSE)
    for card, count, block, seed in product((CARD, UPGRADED), (0, 1, 4, 12), (0, 18, 20), (0, 42)):
        held = [{"copy": f"held-{i}", "kind": kinds[i % len(kinds)].name.lower()} for i in range(count)]
        cards = {entry["copy"]: CardDefinition(entry["copy"], 0, (), card_kind=kinds[i % len(kinds)],
                 power=kinds[i % len(kinds)] == CardKind.POWER) for i, entry in enumerate(held)}
        cards[card.key] = card
        state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=40, enemy_attack=0)
        state.hand, state.energy, state.block = [card.key] + [entry["copy"] for entry in held], 2, block
        state.rng = RNG(seed)
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "held": held, "block": block, "seed": seed,
                      "after": {"python_block": after.block, "block": min(20, after.block),
                                "energy": after.energy, "hand": after.hand,
                                "discard": after.discard_pile, "exhaust": after.exhaust_pile,
                                "rng_state": after.rng.state},
                      "classification": "official_block_cap_correction" if after.block > 20 else "python_catalog_parity"})
    return {"schema_version": 1, "reference": "cards.spirit_shield; legal_actions and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/spirit_shield.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
