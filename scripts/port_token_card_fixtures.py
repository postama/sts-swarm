"""Actual cards over stored token counts, payment, hidden draws and modifiers."""
import argparse
import importlib
import itertools
import json
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, legal_actions, new_game, step
from spire_rl.game.rng import RNG
from spire_rl.game.engine import _effective_card_cost


def fixtures(name):
    module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
    cases = []
    for card in (module.CARD, module.UPGRADED):
        modifiers = ((0, 0, 0), (2, 0, 1), (2, 1, 1), (0, 1, 0)) if card.is_attack else ((0, 0, 0),)
        for tokens, energy, block, blocked, seed, modifier in itertools.product(
                (0, 1, 4, 5), (0, 1, 6), (0, 19), (False, True), (0, 42), modifiers):
            others = ["idle", "draw-a", "discard-a", "discard-b"]
            cards = {key: CardDefinition(key, 0, ()) for key in others}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=200, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key, "idle"], ["draw-a"], ["discard-a", "discard-b"]
            state.energy, state.miracles, state.block, state.no_draw = energy, tokens, block, blocked
            strength, weak, vulnerable = modifier
            state.player_strength, state.player_weak, state.enemy_vulnerable = modifier
            state.enemy_block, state.rng = 3, RNG(seed)
            actions = [a for a in legal_actions(state) if isinstance(a, PlayCard) and a.hand_index == 0]
            for action in actions:
                result = step(state, action)
                cost = action.x_energy if action.x_energy is not None else _effective_card_cost(state, card)
                paid_energy = max(0, energy - cost)
                example = {"key": card.key, "seed": seed,
                    "before": {"energy": energy, "miracles": tokens, "strength": strength, "weak": weak,
                               "vulnerable": vulnerable, "enemy_block": 3, "enemy_hp": 200, "enemy_max_hp": 200,
                               "block": block, "draw_blocked": blocked},
                    "after": {"hp": result.enemy_hp, "player_hp": result.player_hp, "enemy_block": result.enemy_block,
                              "vulnerable": result.enemy_vulnerable, "enemy_weak": result.enemy_weak,
                              "strength": result.player_strength, "weak": result.player_weak,
                              "energy": paid_energy, "miracles": result.miracles, "block": min(20, result.block),
                              "draw_blocked": result.no_draw, "hand": result.hand, "draw": result.draw_pile,
                              "discard": result.discard_pile, "exhaust": result.exhaust_pile,
                              "powers": result.active_powers, "rng_state": result.rng.state},
                    "python_energy": result.energy,
                    "classification": ("official_miracle_cap_correction" if paid_energy != result.energy else
                                       "block_cap_correction" if result.block > 20 else "python_catalog_parity")}
                if action.x_energy is not None:
                    example["x_energy"] = action.x_energy
                cases.append(example)
    return {"schema_version": 1, "reference": f"actual cards.{name}; legal_actions and PlayCard", "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("card")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.write_text(json.dumps(fixtures(args.card), separators=(",", ":")) + "\n")
