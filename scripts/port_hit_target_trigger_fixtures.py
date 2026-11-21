"""Actual Envenom callbacks supply reference hit-recipient and deferred-liveness evidence."""
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.powers.envenom import POWER
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG
from scripts.port_poison_fixtures import snapshot


def fixtures():
    cases = []
    for area, damage, hp, block, stacks, seed in itertools.product(
        (False, True), (0, 2), (1, 5), (0, 3), (1, 2), (0, 42)
    ):
        target = Target.ALL_ENEMIES if area else Target.ENEMY
        card = CardDefinition("probe", 1, (Effect(EffectType.DEAL_DAMAGE, damage, target),) * 2)
        enemies = tuple(EnemyDefinition(f"e{i}", hp, 0) for i in range(2))
        state = new_game(deck=(), cards={"probe": card}, enemies=enemies)
        for member in state.enemy_members:
            member.block = block
        state.enemy_block = block
        state.hand, state.energy, state.rng = ["probe"], 1, RNG(seed)
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        after = step(state, PlayCard(0))
        cases.append({"area": area, "damage": damage, "hp": hp, "block": block,
                      "stacks": stacks, "seed": seed,
                      "after": {**snapshot(after), "discard": after.discard_pile}})
    return {"schema_version": 1, "reference": "actual Envenom POWER callbacks during generic two-hit cards",
            "classification": "python_hit_recipient_and_deferred_liveness_resources_not_named_card_verification", "cases": cases}


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/hit_target_trigger.json"
    path.write_text(json.dumps(fixtures(), indent=2) + "\n")
