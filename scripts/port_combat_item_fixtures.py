"""Shared Python replay snapshots for routine potion and relic combat effects."""

import json
from pathlib import Path

from spire_rl.game import CardDefinition, CardKind, ChooseEnemyTarget, UsePotion, legal_actions, new_game, step
from spire_rl.game.content.board_game.potions import POTIONS
from spire_rl.game.content.board_game.relics import RELICS
from spire_rl.game.boss_relic_deck import shuffled_boss_relic_deck
from spire_rl.game.definitions import Trigger
from spire_rl.game.potion_deck import POTION_DRAW_ID, shuffled_potion_deck
from spire_rl.game.relic_deck import shuffled_relic_deck
from spire_rl.game.engine import _trigger


def snapshot(state):
    return {
        "hp": state.player_hp,
        "block": state.block,
        "energy": state.energy,
        "strength": state.player_strength,
        "weak": state.player_weak,
        "vulnerable": state.player_vulnerable,
        "enemy_hp": state.enemy_hp,
        "enemy_weak": state.enemy_weak,
        "enemy_vulnerable": state.enemy_vulnerable,
        "hand": list(state.hand),
        "draw": list(state.draw_pile),
        "potions": [potion.key for potion in state.potions],
    }


def combat(**items):
    cards = {key: CardDefinition(key, 0, (), card_kind=CardKind.SKILL) for key in ("a", "b", "c", "d")}
    state = new_game(deck=(), cards=cards, player_hp=4, player_max_hp=10,
                     enemy_hp=12, enemy_attack=0, **items)
    state.draw_pile = list(cards)
    return state


def relic_case(key, trigger, event, *, block=0, repeats=1, face=None):
    state = combat()
    state.relics = (RELICS[key],)
    state.block = block
    if face is not None:
        state.enemy_roll = face
    before = snapshot(state)
    for _ in range(repeats):
        _trigger(state, trigger)
        while state.pending_enemy_target_effects:
            action = next(action for action in legal_actions(state) if isinstance(action, ChooseEnemyTarget))
            state = step(state, action)
    return {"relic": key, "event": event, "repeats": repeats, "face": face, "before": before,
            "after": snapshot(state)}


def potion_case(key, field_setup):
    state = combat(potions=(POTIONS[key],))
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
    relic_triggers = [
        ("BGAnchor", Trigger.COMBAT_START, "combat_start"),
        ("BGBag of Preparation", Trigger.COMBAT_START, "combat_start"),
        ("BGBird Faced Urn", Trigger.POWER_CARD_PLAYED, "power_played"),
        ("BGBlack Blood", Trigger.VICTORY, "combat_end"),
        ("BGBlood Vial", Trigger.COMBAT_START, "combat_start"),
        ("BoardGame:BurningBlood", Trigger.VICTORY, "combat_end"),
        ("BGLantern", Trigger.FIRST_TURN_START, "combat_start"),
        ("BGRing of the Snake", Trigger.COMBAT_START, "combat_start"),
        ("BGOrichalcum", Trigger.END_TURN, "turn_end"),
        ("BGRed Skull", Trigger.DRAW_PILE_SHUFFLED, "draw_pile_shuffled"),
    ]
    relics = [relic_case(*relic) for relic in relic_triggers]
    relics.append(relic_case(*relic_triggers[-2], block=1))
    relics.append(relic_case(*relic_triggers[-1], repeats=2))
    die_relics = {
        "BGCaptainsWheel": 3,
        "BGHornCleat": 2,
        "BGInkBottle": 5,
        "BGOddly Smooth Stone": 4,
        "BGPen Nib": 5,
        "BGPocketwatch": 3,
        "BGRedMask": 6,
        "BGSundial": 2,
        "BGTheBoot": 4,
        "BGMercury Hourglass": 2,
        "BGStoneCalendar": 4,
        "BGTungstenRod": 5,
        "BGVajra": 2,
        "BGHappy Flower": 4,
        "BGDuality": 4,
        "BGGremlin Horn": 5,
        "BGSnecko Eye": 1,
    }
    for key, face in die_relics.items():
        nonmatching_face = 3 if face == 2 else 1
        faces = (face,) if key == "BGSnecko Eye" else (face, nonmatching_face)
        relics.extend(relic_case(key, Trigger.DIE_LOCK, "die_locked", face=roll) for roll in faces)
    relics.extend(relic_case(key, Trigger.DIE_LOCK, "die_locked", face=face)
                  for key, face in (("BGDuality", 2), ("BGGremlin Horn", 4), ("BGSnecko Eye", 3)))
    return {
        "schema_version": 1,
        "relics": relics,
        "decks": [
            {
                "seed": seed,
                "potions": [POTION_DRAW_ID.get(key, key) for key in shuffled_potion_deck(seed)],
                "relics": shuffled_relic_deck(seed),
                "boss": shuffled_boss_relic_deck(seed),
            }
            for seed in (0, 7, 2026)
        ],
        "potions": [potion_case(key, setup) for key, setups in scenarios.items() for setup in setups],
    }


if __name__ == "__main__":
    destination = Path(__file__).resolve().parents[1] / "elixir/test/fixtures/combat_items.json"
    destination.write_text(json.dumps(fixtures(), indent=2) + "\n")
