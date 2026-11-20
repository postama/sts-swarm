"""Actual Python stance transitions, grouped hits and end-turn resource checkpoints."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Stance, Target, new_game, step
from spire_rl.game.engine import _resolve
from spire_rl.game.rng import RNG


def fixtures():
    transitions, hits, turns = [], [], []
    for before, after, energy, seed in product(Stance, Stance, (0, 5, 6), (0, 42)):
        state = new_game(deck=(), cards={}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.stance, state.energy, state.rng = before, energy, RNG(seed)
        _resolve(state, Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=after))
        transitions.append({"before": before.name.lower(), "after": after.name.lower(),
                            "energy": energy, "seed": seed, "after_energy": state.energy,
                            "changed": state.stance_changed_this_turn, "rng_state": state.rng.state})
    card = CardDefinition("hits", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),) * 3)
    for stance, strength, weak, vulnerable, block in product(Stance, (0, 8), (0, 1), (0, 1), (0, 3)):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.stance, state.player_strength, state.player_weak = [card.key], stance, strength, weak
        state.enemy_block, state.enemy_vulnerable = block, vulnerable
        after = step(state, PlayCard(0))
        hits.append({"stance": stance.name.lower(), "strength": strength, "weak": weak,
                     "vulnerable": vulnerable, "block": block, "after_hp": after.enemy_hp,
                     "after_block": after.enemy_block, "after_weak": after.player_weak,
                     "after_vulnerable": after.enemy_vulnerable})
    for stance, hp, block in product(Stance, (1, 10), (0, 1, 2)):
        state = new_game(deck=(), cards={}, player_hp=hp, enemy_hp=100, enemy_attack=0)
        state.hand, state.draw_pile, state.discard_pile = [], [], []
        state.stance, state.block = stance, block
        after = step(state, EndTurn())
        turns.append({"stance": stance.name.lower(), "hp": hp, "block": block,
                      "after_hp": after.player_hp, "after_block": after.block,
                      "lost": after.player_hp == 0})
    return {"schema_version": 1, "reference": "CHANGE_STANCE; actual grouped PlayCard; EndTurn",
            "classification": "python_resource_parity",
            "comparison_scope": "transition resources/RNG, grouped hit resources and end-turn HP/reset; not full combat RNG parity",
            "transitions": transitions, "hits": hits, "turns": turns}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/stances.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
