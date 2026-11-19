"""Catalog costs after actual blocked damage, HP loss and healing histories."""
import argparse
import importlib
import json
from itertools import product
from pathlib import Path
from spire_rl.game import Effect, EffectType, PlayCard, Target, legal_actions, new_game, step
from spire_rl.game.engine import _effective_card_cost, _resolve


def fixtures(name):
    module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
    cases = []
    histories = [[], [("damage", 3)], [("lose_hp", 1), ("heal", 1)],
                 [("lose_hp", 1), ("heal", 1), ("lose_hp", 1), ("heal", 1)]]
    for card in (module.CARD, module.UPGRADED):
        for history, energy in product(histories, (0, 1, 2, 3)):
            state = new_game(deck=(), cards={card.key: card}, enemy_hp=40, enemy_attack=0,
                             player_hp=10, player_max_hp=10)
            state.hand, state.energy, state.block = [card.key], energy, 5
            total = 0
            for op, amount in history:
                effect = Effect({"damage": EffectType.DEAL_DAMAGE, "lose_hp": EffectType.LOSE_HP,
                                 "heal": EffectType.HEAL}[op], amount, Target.PLAYER if op == "damage" else Target.SELF)
                before = state.player_hp
                _resolve(state, effect)
                total += max(0, before - state.player_hp)
            state.player_strength, state.player_weak = 1, 1
            state.enemy_vulnerable, state.enemy_block = 1, 1
            cost = _effective_card_cost(state, card)
            playable = PlayCard(0) in legal_actions(state)
            after = step(state, PlayCard(0)) if playable else state
            cases.append({"key": card.key, "history": history, "energy": energy, "cost": cost,
                          "hp_lost": total, "played": playable, "after_energy": after.energy,
                          "hp": after.enemy_hp, "enemy_block": after.enemy_block,
                          "weak": after.player_weak, "vulnerable": after.enemy_vulnerable,
                          "player_hp": after.player_hp, "block": after.block,
                          "hand": after.hand, "discard": after.discard_pile})
    return {"schema_version": 1, "classification": "python_catalog_parity",
            "reference": f"cards.{name}; _resolve, _effective_card_cost, legal_actions and step/PlayCard",
            "cases": cases}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("card", choices=("masterful_stab", "blood_for_blood"))
    args = parser.parse_args()
    destination = Path(__file__).resolve().parents[1] / f"elixir/test/fixtures/{args.card}.json"
    destination.write_text(json.dumps(fixtures(args.card), indent=2) + "\n")
