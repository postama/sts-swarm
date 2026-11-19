"""Actual Dagger Throw plays; preserve raw Python discard order beside correction."""
import json
from itertools import product
from pathlib import Path

from spire_rl.game import CardDefinition, DiscardCard, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards.dagger_throw import CARD, UPGRADED
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    for card in (CARD, UPGRADED):
        for modifiers, block, draw_count, blocked, seed in product(
            ((0, 0, 0), (2, 0, 0), (1, 1, 1)), (0, 3), (0, 1), (False, True), (0, 42)
        ):
            strength, weak, vulnerable = modifiers
            draw = ["draw"] if draw_count else []
            cards = {key: CardDefinition(key, 0, ()) for key in ("old", "draw", "a", "b")}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, enemy_hp=30, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key, "old"], draw, ["a", "b"]
            state.energy, state.no_draw, state.rng = 1, blocked, RNG(seed)
            state.player_strength, state.player_weak = strength, weak
            state.enemy_vulnerable, state.enemy_block = vulnerable, block
            played = step(state, PlayCard(0))
            results = []
            for action in legal_actions(played):
                if not isinstance(action, DiscardCard):
                    continue
                selected = [played.hand[action.hand_index]]
                after = step(played, action)
                corrected = list(after.discard_pile)
                corrected.remove(card.key)
                corrected.append(card.key)
                results.append({"selected": selected, "hand": after.hand, "draw": after.draw_pile,
                                "python_discard": after.discard_pile, "discard": corrected,
                                "energy": after.energy, "hp": after.enemy_hp, "block": after.enemy_block,
                                "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                                "rng_state": after.rng.state, "manual_discards": after.cards_discarded_this_turn})
            cases.append({"key": card.key, "strength": strength, "weak": weak, "vulnerable": vulnerable,
                          "block": block, "draw": draw, "blocked": blocked, "seed": seed, "results": results})
    return {"schema_version": 1, "reference": "cards.dagger_throw; PlayCard/DiscardCard",
            "correction": "printed discard before played-card cleanup", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/dagger_throw.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
