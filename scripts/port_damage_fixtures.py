"""Exercise Python's actual card-play path for unmodified damage parity."""
import json
from pathlib import Path

from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step


def fixtures():
    cases = []
    for hp in (1, 3, 10):
        for block in (0, 2, 5):
            for damage in (0, 1, 3, 12):
                card = CardDefinition("port-fixture", 0, (
                    Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),))
                state = new_game(deck=(card.key,), cards={card.key: card},
                                 hand_size=1, enemy_hp=hp, enemy_attack=0)
                state.enemy_block = block
                result = step(state, PlayCard(0))
                cases.append({"hp": hp, "block": block, "damage": damage,
                              "after_hp": result.enemy_hp, "after_block": result.enemy_block})
    return {"schema_version": 1, "reference": "game.engine.step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/damage.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
