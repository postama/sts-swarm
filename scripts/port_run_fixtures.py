"""Generate deterministic Python Event and mapped-run replays."""

import argparse
import json
from pathlib import Path

from spire_rl.game import (
    CardDefinition, CardKind, Effect, EffectType, MapRoom, PlayCard, RunMap, Target,
    legal_actions, step,
)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.encounters import ENCOUNTERS
from spire_rl.game.run import (
    available_event_options,
    begin_combat,
    claim_gold_reward,
    claim_normal_card_choice,
    choose_event_option,
    enter_room,
    finish_combat,
    move_to_map_room,
    new_run,
    open_normal_card_pack,
    rest_at_campfire,
)
from spire_rl.game.definitions import RoomKind
from spire_rl.game.rng import RNG


def event_case(event, deck, steps, *, gold=0, hp=12, curses=(), block=0, event_seed=0):
    """Record resources, reference options, and each settled transition."""
    initial = {
        "event": event,
        "deck": list(deck),
        "gold": gold,
        "hp": hp,
        "block": block,
        "curses": list(curses),
        "event_seed": event_seed,
    }
    state = new_run(
        deck,
        CARDS,
        player_hp=hp,
        player_max_hp=12,
        player_block=block,
        gold=gold,
        curse_deck=curses,
        event_deck=(event,),
        event_seed=event_seed,
    )
    state = enter_room(state, RoomKind.EVENT)
    replay = []
    for key, kwargs, actions in steps:
        legal = sorted(available_event_options(state))
        if key not in legal:
            raise ValueError(f"{key!r} is illegal for {event!r}, valid: {legal!r}")
        state = choose_event_option(state, key, **kwargs)
        replay.append(
            {
                "legal_event_options": legal,
                "actions": actions,
                "after": {
                    "hp": state.player_hp,
                    "gold": state.gold,
                    "block": state.player_block,
                    "deck": list(state.deck),
                    "curse_count": len(state.curse_deck),
                    "die_face": state.event_die_face,
                    "event_open": state.active_event is not None,
                },
            }
        )
    return {"initial": initial, "replay": replay}


def option(key, **kwargs):
    return (key, kwargs, [["event", key]])


def card_choice(key, indices, operation):
    return (key, {f"{operation}_card_indices": indices}, [
        ["event", key], ["deck_choice", [f"c{i}" for i in indices]]
    ])


def roll(key):
    return (key, {}, [["event", key], ["lock_die"]])


def seed_for_face(face):
    return next(seed for seed in range(100) if int(RNG(seed).random() * 6) + 1 == face)


def fixture():
    strike = "BGStrike_R"
    defend = "BGDefend_R"
    purifier = event_case("BGPurificationShrine", (strike, "BGParasite", "BGInjury"),
                          [option("cleanse")])
    # Rulebook v2.30, p. 9 shows the full Purifier face.
    purifier["replay"][0]["printed_legal_event_options"] = ["cleanse", "pray"]
    moai = event_case("BGTheMoaiHead", (strike,), [option("heal")], hp=4, block=2)
    altar = event_case("BGForgottenAltar", (strike,), [option("shed_blood")], block=2)
    # These imported choices both explicitly say to lose 2 HP. Preserve
    # Python's normal-damage output and replay the direct HP loss expectation.
    for case in (moai, altar):
        case["replay"][0]["rule_after_overrides"] = {"hp": 10, "block": 2}
    cases = [
        event_case("BGThe Cleric", (strike, defend), [option("heal")], gold=2, hp=7),
        event_case("BGThe Cleric", (strike, defend),
                   [card_choice("remove", (1,), "remove")], gold=5),
        event_case("BGLiving Wall", (strike, defend), [card_choice("grow", (0,), "upgrade")]),
        event_case("BGBack to Basics", (strike, strike, defend), [option("upgrade_starters")]),
        purifier,
        event_case("BGGolden Wing", (strike, defend),
                   [card_choice("purge", (0,), "remove")], block=1),
        event_case("BGGolden Shrine", (strike,), [option("desecrate")],
                   curses=("BGInjury", "BGWrithe")),
        event_case("BGDrug Dealer", (strike, defend),
                   [option("drink_vial"), card_choice("choose_upgrade", (1,), "upgrade")]),
        event_case("BGBonfire Elementals", (strike, "BGFeed"),
                   [("offer_card", {"remove_card_indices": (1,)},
                     [["event_card", "offer_card", "c1"]])], hp=6),
        event_case("BGDesigner", (strike, defend),
                   [("full_service", {"remove_card_indices": (0,), "upgrade_card_indices": (0,)},
                     [["event_card", "full_service", "c0"], ["deck_choice", ["c1"]]])], gold=5),
        event_case("BGBig Fish", (strike, defend), [option("banana")], hp=11),
        event_case("BGBig Fish", (strike, defend), [option("donut")]),
        event_case("BGBeggar", (strike, defend),
                   [card_choice("pay_and_purge", (1,), "remove")], gold=2),
        event_case("BGUpgrade Shrine", (strike, defend),
                   [card_choice("pray", (1,), "upgrade")]),
        event_case("BGGolden Shrine", (strike,), [option("pray")]),
        event_case("BGAccursed Blacksmith", (strike, defend),
                   [card_choice("forge", (1,), "upgrade")], block=2),
        event_case("BGKnowing Skull", (strike,),
                   [option("ask"), option("first_gold"), option("after_gold_leave")],
                   block=2),
        event_case("BGThe Library", (strike,), [option("sleep")], hp=5),
        moai,
        altar,
        event_case("BGTombRedMask", (strike,), [option("leave")], gold=2),
        event_case("BGThe Woman in Blue", (strike,), [option("leave")], gold=1, block=2),
        event_case("BGWorldOfGoop", (strike,), [option("gather_gold")], block=1),
        event_case("BGWindingHalls", (strike,), [option("writhe")], hp=6,
                   curses=("BGWrithe", "BGInjury")),
        event_case("BGScrap Ooze", (strike,), [roll("reach"), option("take_gold")],
                   block=1, event_seed=seed_for_face(3)),
        event_case("BGScrap Ooze", (strike,),
                   [roll("reach"), roll("reach_again"), option("take_gold")],
                   block=1, event_seed=57),
    ]
    # Imported option text uses HP loss for these choices. The generated
    # reference still records Python's Block-consuming damage at each step.
    for case in cases:
        event = case["initial"]["event"]
        if event in ("BGGolden Wing", "BGWorldOfGoop"):
            case["replay"][0]["rule_after_overrides"] = {"hp": 10, "block": 1}
        elif event == "BGScrap Ooze":
            hp = case["initial"]["hp"]
            for frame in case["replay"]:
                if frame["actions"][0][1] in ("reach", "reach_again"):
                    hp -= 1
                frame["rule_after_overrides"] = {"hp": hp, "block": 1}

    for face, result in [
        (1, option("take_1")),
        (3, option("take_3")),
        (4, option("take_4")),
        (5, card_choice("take_5", (0,), "remove")),
        (6, option("take_6")),
    ]:
        wheel = event_case(
            "BGWheel of Change",
            (strike, defend),
            [roll("spin"), result],
            hp=7,
            curses=("BGParasite", "BGInjury") if face == 4 else (),
            event_seed=seed_for_face(face),
        )
        if face == 4:
            # The printed prize gains one Curse. Rulebook p. 7 takes the top
            # card, while the frozen Python implementation takes the second.
            wheel["replay"][-1]["rule_after_overrides"] = {
                "deck": [strike, defend, "BGParasite"],
            }
        cases.append(wheel)
    cases.extend(
        event_case(
            "BGTheJoust",
            (strike,),
            [option("watch"), roll("wager_gold"), option("accept")],
            gold=3,
            event_seed=seed_for_face(face),
        )
        for face in (2, 5)
    )
    return {
        "schema_version": 1,
        "classification": "python_reference_with_explicit_rule_expectations",
        "source": "spire_rl/game/run.py and the registered Python Event definitions",
        "scenarios": cases,
    }



def mapped_run_fixture():
    """Follow an actual Python combat through rewards, map travel, and Rest."""
    strike = CardDefinition(
        "replay-strike", 1, (Effect(EffectType.DEAL_DAMAGE, 100, Target.ENEMY),),
        card_kind=CardKind.ATTACK,
    )
    deck = ("BGAnger", "BGCleave", "BGDefend_R")
    route = RunMap(
        (MapRoom("fight", 0, RoomKind.COMBAT), MapRoom("rest", 1, RoomKind.CAMPFIRE)),
        (("fight", "rest"),), "fight",
    )
    state = new_run(
        (strike.key,), {**CARDS, strike.key: strike}, player_hp=5, player_max_hp=10,
        gold=3, normal_reward_deck=deck, run_map=route,
    )
    frames = []

    def record(action, next_run, *, combat=None, legal=None):
        """Capture reference facts visible at the settled decision."""
        pending = []
        if next_run.pending_gold_rewards:
            pending.append("gold")
        if next_run.pending_normal_card_packs and not next_run.pending_normal_card_options:
            pending.append("normal")
        snapshot = {
            "position": next_run.map_position,
            "hp": next_run.player_hp,
            "gold": next_run.gold,
            "master_deck": list(next_run.deck),
            "unrevealed": pending,
            "offer": list(next_run.pending_normal_card_options),
        }
        if combat is not None:
            snapshot["combat"] = {
                "hp": combat.player_hp, "enemy_hp": combat.enemy_hp, "energy": combat.energy,
                "hand": list(combat.hand), "winner": combat.winner,
            }
        frames.append({"action": action, "after": snapshot, "legal": legal})

    state = enter_room(state, RoomKind.COMBAT)
    record(["enter", "fight"], state, legal=[["begin_combat"]])
    enemy = ENCOUNTERS["BGCultist"]
    combat = begin_combat(state, enemy, seed=82)
    actions = legal_actions(combat)
    play = next(action for action in actions if isinstance(action, PlayCard))
    assert len(actions) == 2
    record(["begin_combat"], state, combat=combat, legal=[["play"], ["end_turn"]])
    combat = step(combat, play)
    record(["play"], state, combat=combat, legal=[["finish_combat"]])
    state = finish_combat(state, combat)
    assert state.pending_normal_card_packs == 1 and state.pending_gold_rewards == (1,)
    record(["finish_combat"], state, legal=[
        ["claim_gold"], ["skip", "gold"], ["reveal_normal"], ["skip", "normal"]
    ])
    state = claim_gold_reward(state)
    record(["claim_gold"], state, legal=[["reveal_normal"], ["skip", "normal"]])
    state = open_normal_card_pack(state)
    record(["reveal_normal"], state, legal=[
        *[["claim_normal", i] for i, _ in enumerate(state.pending_normal_card_options)],
        ["skip", "normal"]
    ])
    state = claim_normal_card_choice(state, 0)
    record(["claim_normal", 0], state, legal=[["enter", "rest"]])
    state = move_to_map_room(state, "rest")
    # Python exposes each campfire operation through its own function. The one
    # upgradeable reward is also exposed as a native Smith decision here.
    record(["enter", "rest"], state, legal=[["rest"], ["smith", state.deck[1]]])
    state = rest_at_campfire(state)
    record(["rest"], state, legal=[])
    return {
        "schema_version": 1, "encounter": "BGCultist", "normal_deck": list(deck),
        "source": "Python run and combat steps",
        "coupling": "Supply the same encounter and ordered physical reward deck. The card "
                    "kills the scripted enemy before its turn, so the native shared die is immaterial.",
        "frames": frames,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="verify the checked-in replay")
    args = parser.parse_args()
    directory = Path(__file__).resolve().parents[1] / "elixir/test/fixtures"
    for filename, data in (("run_events.json", fixture()), ("run_route.json", mapped_run_fixture())):
        path = directory / filename
        rendered = json.dumps(data, indent=2, sort_keys=True) + "\n"
        if args.check:
            if not path.exists() or path.read_text() != rendered:
                raise SystemExit(f"{filename} is out of date")
        else:
            path.write_text(rendered)


if __name__ == "__main__":
    main()
