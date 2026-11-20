"""Python's Simmering Fury modifier applied to generic two-hit cards."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Stance, Target, new_game, step
from spire_rl.game.content.board_game.powers.simmering_fury import POWER
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    hit = Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY)
    card = CardDefinition("two-hit", 1, (hit, hit))
    for stacks, stance, modifiers, block, seed in product((0, 1, 2, 3), Stance,
        ((0, 0, 0), (8, 0, 1), (2, 1, 1), (0, 1, 0)), (0, 3), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.stance, state.rng = [card.key], stance, RNG(seed)
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block = block
        _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF, power=POWER))
        after = step(state, PlayCard(0))
        cases.append({"stacks": stacks, "stance": stance.name.lower(), "strength": modifiers[0],
                      "weak": modifiers[1], "vulnerable": modifiers[2], "block": block, "seed": seed,
                      "after": {"hp": after.enemy_hp, "block": after.enemy_block,
                                "vulnerable": after.enemy_vulnerable, "weak": after.player_weak,
                                "energy": after.energy, "hand": after.hand, "discard": after.discard_pile,
                                "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": "Simmering Fury's wrath_normal_damage_bonus_per_stack; generic step/PlayCard",
            "classification": "python_passive_hit_bonus_parity", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/hit_bonuses.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
