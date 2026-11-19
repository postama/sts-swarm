"""Deferred quantity-scaled reactions through Python's real card-play path."""
import json
from pathlib import Path

from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, RelicDefinition,
                           Target, Trigger, TriggeredEffect, new_game, step)


def fixtures():
    cases = []
    for initial_block in (0, 5):
        for first_damage in (1, 2):
            for limit in (None, 1):
                card = CardDefinition("port-reaction", 0, (
                    Effect(EffectType.DEAL_DAMAGE, first_damage, Target.ENEMY),
                    Effect(EffectType.HEAL, 1, Target.ENEMY),
                    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
                ))
                relic = RelicDefinition("port-reaction-source", (
                    TriggeredEffect(Trigger.ENEMY_DAMAGE_HP_LOST, 1.0, (
                        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
                    ), scale_with_trigger_amount=True, defer_to_action_end=True,
                        max_triggers_per_turn=limit),
                ))
                state = new_game(deck=(card.key,), cards={card.key: card},
                                 relics=(relic,), hand_size=1, enemy_hp=50, enemy_attack=0)
                state.block = initial_block
                result = step(state, PlayCard(0))
                cases.append({"initial_block": initial_block, "first_damage": first_damage,
                              "limit": limit, "enemy_hp": result.enemy_hp, "block": result.block})
    return {"schema_version": 1, "reference": "engine.step/PlayCard deferred enemy HP-loss relic", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/reactions.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
