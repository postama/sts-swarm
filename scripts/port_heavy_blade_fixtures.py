"""Behavioral comparisons with the existing Heavy Blade catalog conversion."""
import json
from pathlib import Path

from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards.heavy_blade import CARD, UPGRADED


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for strength in (0, 1, 3, 8):
            for weak in (0, 1):
                for vulnerable in (0, 1):
                    for block in (0, 4):
                        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                                         enemy_hp=100, enemy_attack=0)
                        state.player_strength, state.player_weak = strength, weak
                        state.enemy_vulnerable, state.enemy_block = vulnerable, block
                        result = step(state, PlayCard(0))
                        cases.append({"key": card.key, "strength": strength, "weak": weak,
                                      "vulnerable": vulnerable, "block": block,
                                      "after_hp": result.enemy_hp, "after_block": result.enemy_block,
                                      "after_strength": result.player_strength, "after_weak": result.player_weak,
                                      "after_vulnerable": result.enemy_vulnerable, "after_energy": result.energy})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "base_authority": "Official rulebook v2.30 p.7 printed card",
            "upgrade_authority": "Pinned Python/Java references; printed upgrade image not checked", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/heavy_blade.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
