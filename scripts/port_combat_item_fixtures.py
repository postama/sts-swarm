"""Shared Python replay snapshots for routine potion and relic combat effects."""

import json
from pathlib import Path

from spire_rl.game import CardDefinition, CardKind, UsePotion, legal_actions, new_game, step
from spire_rl.game.content.board_game.potions import POTIONS


def snapshot(state):
    return {
        "hp": state.player_hp,
        "block": state.block,
        "energy": state.energy,
        "weak": state.player_weak,
        "vulnerable": state.player_vulnerable,
        "enemy_hp": state.enemy_hp,
        "enemy_weak": state.enemy_weak,
        "enemy_vulnerable": state.enemy_vulnerable,
        "hand": list(state.hand),
        "draw": list(state.draw_pile),
        "potions": [potion.key for potion in state.potions],
    }


def potion_case(key, field_setup):
    cards = {key: CardDefinition(key, 0, (), card_kind=CardKind.SKILL) for key in ("a", "b", "c", "d")}
    state = new_game(deck=(), cards=cards, player_hp=4, player_max_hp=10,
                     enemy_hp=12, enemy_attack=0, potions=(POTIONS[key],))
    state.draw_pile = list(cards)
    for field, value in field_setup.items():
        setattr(state, field, value)
    (action,) = (action for action in legal_actions(state) if isinstance(action, UsePotion))
    case = {"potion": key, "before": snapshot(state), "after": snapshot(step(state, action))}
    if key == "BGBlock Potion" and case["after"]["block"] > 20:
        case["python_block"] = case["after"]["block"]
        case["after"]["block"] = 20
        case["rule_correction"] = "v2.30 Block track limit"
    return case


def fixtures():
    scenarios = {
        "BGAncientPotion": [{"player_weak": 2, "player_vulnerable": 1}],
        "BGBlock Potion": [{"block": 0}, {"block": 19}],
        "BGBloodPotion": [{"player_hp": 4}, {"player_hp": 9}],
        "BGEnergy Potion": [{"energy": 2}, {"energy": 5}],
        "BGFearPotion": [{"enemy_vulnerable": 0}, {"enemy_vulnerable": 2}],
        "BGFire Potion": [{}, {"enemy_hp": 4}],
        "BGSwift Potion": [{}, {"draw_pile": ["a"]}],
        "BGWeak_Potion": [{"enemy_weak": 0}, {"enemy_weak": 2}],
    }
    return {
        "schema_version": 1,
        "potions": [potion_case(key, setup) for key, setups in scenarios.items() for setup in setups],
    }


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/combat_items.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
