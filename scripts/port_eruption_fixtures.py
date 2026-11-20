"""Shared actual hit-then-stance plays, defaulting to Eruption's printed definitions."""
import json
from itertools import product
from pathlib import Path
from spire_rl.game import PlayCard, Stance, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.eruption import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures(cards=(CARD, UPGRADED), reference="cards.eruption", terminal_stance=Stance.CALM, include_draw=False):
    cases, terminal = [], []
    for card, stance, modifiers, block, energy, seed in product(
            cards, Stance, ((0, 0, 0), (2, 0, 1), (2, 1, 1), (0, 1, 0)),
            (0, 3), (0, 1, 2, 6), (0, 42)):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy, state.stance = [card.key], energy, stance
        strength, weak, vulnerable = modifiers
        state.player_strength, state.player_weak = strength, weak
        state.enemy_block, state.enemy_vulnerable, state.rng = block, vulnerable, RNG(seed)
        played = PlayCard(0) in legal_actions(state)
        after = step(state, PlayCard(0)) if played else state
        cases.append({"key": card.key, "stance": stance.name.lower(), "strength": strength,
                      "weak": weak, "vulnerable": vulnerable, "block": block,
                      "energy": energy, "seed": seed, "played": played,
                      "after": {"hp": after.enemy_hp, "block": after.enemy_block,
                                "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                                "stance": after.stance.name.lower(), "energy": after.energy,
                                "changed": after.stance_changed_this_turn,
                                "hand": after.hand, "discard": after.discard_pile,
                                "rng_state": after.rng.state,
                                **({"draw": after.draw_pile} if include_draw else {})}})
    for card in cards:
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=1, enemy_attack=0)
        state.hand, state.energy, state.stance = [card.key], card.cost, terminal_stance
        after = step(state, PlayCard(0))
        terminal.append({"key": card.key, "python_stance": after.stance.name.lower(),
                         "python_energy": after.energy, "enemy_hp": after.enemy_hp,
                         "corrected_stance": terminal_stance.name.lower(), "corrected_energy": 0,
                         "classification": "official_immediate_victory_correction",
                         **({"python_draw": after.draw_pile, "python_discard": after.discard_pile}
                            if include_draw else {})})
    return {"schema_version": 1, "reference": f"{reference}; legal_actions and step/PlayCard",
            "cases": cases, "terminal_examples": terminal}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/eruption.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
