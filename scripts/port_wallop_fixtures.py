"""Actual Wallop plays: shields, actual HP loss, overkill and immediate-victory correction."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.wallop import CARD, UPGRADED
from spire_rl.game.definitions import EnemyDefinition
from spire_rl.game.rng import RNG


def fixtures():
    regular = ((card, stance, modifiers, enemy_block, block, 40, False, energy, seed)
               for card, stance, modifiers, enemy_block, block, energy, seed in product(
                   (CARD, UPGRADED), Stance, ((0, 0, 0), (8, 0, 1), (2, 1, 1), (0, 1, 0)),
                   (0, 1, 3), (0, 19), (1, 2), (0, 42)))
    lethal = ((card, stance, (strength, 0, 0), enemy_block, block, hp, another, 2, 0)
              for card, stance, strength, enemy_block, block, hp, another in product(
                  (CARD, UPGRADED), (Stance.NEUTRAL, Stance.WRATH), (0, 8), (0, 1), (0, 19, 20), (1, 2), (False, True)))
    cases = []
    for card, stance, modifiers, enemy_block, block, hp, another, energy, seed in (*regular, *lethal):
        target = EnemyDefinition("target", hp, 0)
        enemies = (target, EnemyDefinition("other", 40, 0)) if another else (target,)
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemies=enemies)
        state.hand, state.energy, state.block, state.stance = [card.key], energy, block, stance
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.enemy_block, state.rng = enemy_block, RNG(seed)
        played = PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0)) if played else state
        won = played and after.enemy_hp == 0 and not another
        cases.append({"key": card.key, "stance": stance.name.lower(), "strength": modifiers[0],
                      "weak": modifiers[1], "vulnerable": modifiers[2], "enemy_block": enemy_block,
                      "block": block, "hp": hp, "another": another, "energy": energy, "seed": seed,
                      "played": played, "won": won,
                      "after": {"hp": after.enemy_hp, "enemy_block": after.enemy_block,
                                "vulnerable": 0 if after.enemy_hp == 0 else after.enemy_vulnerable,
                                "weak": after.player_weak, "python_block": after.block,
                                "block": block if won else min(20, after.block), "energy": after.energy,
                                "hand": after.hand, "discard": after.discard_pile, "rng_state": after.rng.state},
                      "classification": "official_immediate_victory_correction" if won else
                          "official_block_cap_correction" if after.block > 20 else "python_catalog_parity"})
    return {"schema_version": 1, "reference": "cards.wallop; legal_actions and step/PlayCard",
            "overkill_evidence": "Python actual HP-loss behavior; independent printed rule pending", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/wallop.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
