"""Actual Sash Whip plays over stance predicates, hit modifiers and Weak caps."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.sash_whip import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases, terminal = [], []
    for card, stance, modifiers, enemy_weak, block, seed in product(
            (CARD, UPGRADED), Stance, ((0, 0, 0), (2, 0, 1), (2, 1, 1), (0, 1, 0)),
            (0, 2, 3), (0, 3), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy, state.stance = [card.key], 1, stance
        strength, weak, vulnerable = modifiers
        state.player_strength, state.player_weak = strength, weak
        state.enemy_block, state.enemy_vulnerable, state.enemy_weak = block, vulnerable, enemy_weak
        state.rng = RNG(seed)
        assert PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0))
        cases.append({"key": card.key, "stance": stance.name.lower(), "strength": strength,
                      "weak": weak, "vulnerable": vulnerable, "enemy_weak": enemy_weak,
                      "block": block, "seed": seed,
                      "after": {"hp": after.enemy_hp, "block": after.enemy_block,
                                "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                                "enemy_weak": after.enemy_weak, "energy": after.energy,
                                "hand": after.hand, "discard": after.discard_pile,
                                "rng_state": after.rng.state}})
    for card in (CARD, UPGRADED):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=1, enemy_attack=0)
        state.hand, state.energy, state.stance, state.enemy_weak = [card.key], 1, Stance.CALM, 1
        after = step(state, PlayCard(0))
        terminal.append({"key": card.key, "enemy_hp": after.enemy_hp, "python_weak": after.enemy_weak,
                         "corrected_weak": 0, "classification": "official_victory_and_defeat_token_cleanup_correction"})
    return {"schema_version": 1, "reference": "cards.sash_whip; legal_actions and step/PlayCard",
            "cases": cases, "terminal_examples": terminal}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/sash_whip.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
