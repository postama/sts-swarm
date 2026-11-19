"""Base card lifecycle comparisons; statuses, intrinsic hooks and phases are separate ports."""
import json
from pathlib import Path

from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, PlayCard, Target,
                           legal_actions, new_game, step)
from spire_rl.game.rng import RNG


def fixtures():
    cases = []
    scenarios = [
        ("damage", 1, "attack", "enemy", "discard", [("damage", 3, "enemy")]),
        ("draw", 1, "skill", "none", "discard", [("draw", 3, "self")]),
        ("exhaust", 1, "skill", "none", "exhaust", [("draw", 1, "self")]),
        ("power", 1, "power", "none", "powers", [("gain_block", 2, "self")]),
        ("rebound", 1, "skill", "none", "draw", [("gain_block", 2, "self")]),
        ("lose_hp", 1, "skill", "none", "discard", [("lose_hp", 2, "self"), ("heal", 5, "self")]),
        ("kill", 1, "attack", "enemy", "discard", [("damage", 10, "enemy"), ("gain_block", 3, "self")]),
    ]
    effect_types = {"damage": EffectType.DEAL_DAMAGE, "draw": EffectType.DRAW_CARDS,
                    "gain_block": EffectType.GAIN_BLOCK, "lose_hp": EffectType.LOSE_HP, "heal": EffectType.HEAL}
    for name, cost, kind, target, destination, effects in scenarios:
        for energy in (0, 1, 3):
            for seed in (0, 42):
                body = tuple(Effect(effect_types[op], amount, Target.ENEMY if side == "enemy" else Target.SELF)
                             for op, amount, side in effects)
                card = CardDefinition("play", cost, body, card_kind=CardKind[kind.upper()],
                                      exhaust=destination == "exhaust", power=destination == "powers",
                                      rebound=destination == "draw")
                cards = {key: CardDefinition(key, 0, (), card_kind=CardKind.SKILL)
                         for key in ("idle", "a", "b", "c")}
                cards[card.key] = card
                cards["locked"] = CardDefinition("locked", 0, (), playable=False, card_kind=CardKind.STATUS)
                state = new_game(deck=(), cards=cards, enemy_hp=5, enemy_attack=0, player_hp=2,
                                 player_max_hp=10)
                state.hand = ["play", "idle", "locked"]
                state.draw_pile = ["a"]
                state.discard_pile = ["b", "c"]
                state.energy = energy
                state.rng = RNG(seed)
                legal = [state.hand[action.hand_index] for action in legal_actions(state)
                         if isinstance(action, PlayCard)]
                result = step(state, PlayCard(0)) if "play" in legal else state
                correction = {}
                if "play" in legal and name == "lose_hp":
                    correction = {"player_hp": 0, "winner": "enemy"}
                elif "play" in legal and name == "kill":
                    correction = {"block": 0}
                cases.append({"name": name, "cost": cost, "kind": kind, "target": target,
                              "destination": destination, "effects": effects, "energy": energy, "seed": seed,
                              "legal": legal, "played": "play" in legal,
                              "classification": "official_rule_correction" if correction else "python_parity",
                              "correction": correction,
                              "after": {"player_hp": result.player_hp, "block": result.block,
                                        "enemy_hp": result.enemy_hp, "enemy_block": result.enemy_block,
                                        "energy": result.energy, "hand": result.hand,
                                        "draw": result.draw_pile, "discard": result.discard_pile,
                                        "exhaust": result.exhaust_pile, "powers": result.active_powers,
                                        "rng_state": result.rng.state, "winner": result.winner}})
    return {"schema_version": 1, "reference": "engine.legal_actions and step/PlayCard", "cases": cases}


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/card_play.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
