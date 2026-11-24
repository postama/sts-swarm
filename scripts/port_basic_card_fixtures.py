"""Actual Python catalog plays for individually maintained compositional cards."""
import argparse
import importlib
import json
from itertools import product
from pathlib import Path
from spire_rl.game import CardDefinition, PlayCard, new_game, step
from spire_rl.game.rng import RNG


def fixtures(name, *, dexterities=(0,), hp_values=None, enemy_block_values=None, include_pending_powers=False):
    module_name = {"sadistic_nature_card": "sadistic_nature","juggernaut_card": "juggernaut","a_thousand_cuts_card": "a_thousand_cuts","berserk_card": "berserk","study_card": "study","feel_no_pain_card": "feel_no_pain", "metallicize_card": "metallicize", "demon_form_card": "demon_form", "rushdown_card": "rushdown", "mental_fortress_card": "mental_fortress", "like_water_card": "like_water", "simmering_fury_card": "simmering_fury", "foresight_card": "foresight", "accuracy_card": "accuracy", "infinite_blades_card": "infinite_blades", "distraction_card": "distraction", "noxious_fumes_card": "noxious_fumes", "envenom_card": "envenom"}.get(name, name)
    module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{module_name}")
    cases = []
    if name == "judgment":
        hp_values = hp_values or (1, 6, 7, 8, 9)
        enemy_block_values = enemy_block_values or (0, 5, 20)
    for card in (module.CARD, module.UPGRADED):
        if card.is_attack:
            blocks = (0, 1, 7, 20) if name == "body_slam" else (0,)
            enemy_weaks = (0, 1, 3) if name in ("clothesline", "uppercut", "neutralize") else (0,)
            scenarios = product((0, 2), (0, 1), (0, 1, 3), enemy_block_values or (0, 3), blocks, (False,), (0, 42), enemy_weaks)
        else:
            strengths = (0, 1, 4, 7, 8) if name in ("inflame", "rupture", "limit_break") else (0,)
            blocks = (0, 1, 4, 10, 11, 19, 20) if name == "entrench" else (0, 19)
            enemy_weaks = (0, 1, 2, 3) if name in ("disarm", "blind") else (0,)
            enemy_vulnerables = (0, 1, 2, 3) if name in ("terror", "trip") else (0,)
            scenarios = product(strengths, (0, 2, 3) if name == "panacea" else (0,), enemy_vulnerables, enemy_block_values or (0,), blocks, (False, True), (0, 42), enemy_weaks)
        for strength, weak, vulnerable, enemy_block, block, blocked, seed, enemy_weak, enemy_hp, energy, player_vulnerable, dexterity in (
            (*scenario, hp, energy, pv, dexterity) for scenario in scenarios for hp in (hp_values or ((39, 40) if name == "backstab" else (40,)))
            for energy in ((0, 5, 6) if name == "setup" else (3,))
            for pv in ((0, 2, 3) if name == "panacea" else (0,))
            for dexterity in dexterities
        ):
            other = ["idle", "draw-a", "discard-a", "discard-b"]
            cards = {key: CardDefinition(key, 0, ()) for key in other}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=enemy_hp, enemy_attack=0)
            state.hand, state.draw_pile, state.discard_pile = [card.key, "idle"], ["draw-a"], ["discard-a", "discard-b"]
            state.enemy_max_hp = 40
            state.energy, state.block, state.no_draw = energy, block, blocked
            state.player_vulnerable = player_vulnerable
            state.player_dexterity = dexterity
            state.player_strength, state.player_weak = strength, weak
            state.enemy_vulnerable, state.enemy_block, state.rng = vulnerable, enemy_block, RNG(seed)
            state.enemy_weak = enemy_weak
            result = step(state, PlayCard(0))
            cases.append({"key": card.key, "seed": seed,
                "before": {"card_block_bonus": dexterity, "energy": energy, "player_vulnerable": player_vulnerable, "strength": strength, "weak": weak, "vulnerable": vulnerable,
                           "enemy_block": enemy_block, "enemy_weak": enemy_weak, "enemy_hp": enemy_hp, "block": block, "draw_blocked": blocked},
                "after": {**({"pending_power_stacks": result.pending_power_stacks} if include_pending_powers else {}), "hp_loss_cap_remaining": result.player_hp_loss_cap_remaining, "hp_lost_this_turn": result.player_hp_lost_this_turn, "python_barricade": result.player_barricade, "power_stacks": result.power_stacks, "player_vulnerable": result.player_vulnerable, "hp": result.enemy_hp, "player_hp": result.player_hp, "enemy_block": 0 if result.enemy_hp == 0 else result.enemy_block, "python_enemy_block": result.enemy_block,
                          "python_vulnerable": result.enemy_vulnerable,
                          "python_enemy_weak": result.enemy_weak,
                          "enemy_weak": 0 if result.enemy_hp == 0 else result.enemy_weak,
                          "vulnerable": 0 if result.enemy_hp == 0 else result.enemy_vulnerable, "strength": result.player_strength,
                          "weak": result.player_weak, "energy": result.energy,
                          "python_block": result.block, "block": min(20, result.block + (dexterity if name == "wallop" else 0)),
                          "hand": result.hand, "draw": result.draw_pile, "discard": result.discard_pile,
                          "exhaust": result.exhaust_pile,
                          "powers": result.active_powers, "draw_blocked": result.no_draw,
                          "free_grants": sorted(result.hand[i] for i in result.free_hand_indices),
                          "rng_state": result.rng.state},
                "classification": "imported_card_icon_block_bonus_correction" if name == "wallop" and dexterity else "official_defeat_token_cleanup_correction" if result.enemy_hp == 0 and (result.enemy_vulnerable or result.enemy_weak or result.enemy_block) else
                    "official_block_cap_correction" if result.block > 20 else "python_catalog_parity"})
    if include_pending_powers:
        # Native installed Powers schedule their first effect at the next start.
        # Keep the raw deferred source state alongside that equivalent view.
        for case in cases:
            active = case["after"]["power_stacks"]
            pending = case["after"]["pending_power_stacks"]
            case["after"]["elixir_power_stacks"] = {key: active.get(key, 0) + pending.get(key, 0) for key in active.keys() | pending.keys()}
            case["classification"] = "deferred_source_stacks_as_start_turn_trigger"
    if name == "barricade":
        for case in cases:
            # Preserve raw Python stacks; Elixir uses a structured capped Power for the boolean flag.
            case["after"]["elixir_power_stacks"] = {"Barricade": 1} if case["after"]["python_barricade"] else {}
            case["classification"] = "python_flag_as_structured_power"
    document = {"schema_version": 1, "reference": f"cards.{module_name}; step/PlayCard", "cases": cases}
    if name == "dash":
        document["terminal_examples"] = []
        for card in (module.CARD, module.UPGRADED):
            state = new_game(deck=(), cards={card.key: card}, enemy_hp=1, enemy_attack=0)
            state.hand, state.energy, state.block = [card.key], 2, 19
            after = step(state, PlayCard(0))
            document["terminal_examples"].append({"key": card.key, "python_block": after.block,
                "enemy_hp": after.enemy_hp, "corrected_block": 19,
                "classification": "official_immediate_victory_correction"})
    if name == "flash_of_steel":
        document["terminal_examples"] = []
        for card in (module.CARD, module.UPGRADED):
            cards = {card.key: card, "hidden": CardDefinition("hidden", 0, ())}
            state = new_game(deck=(), cards=cards, enemy_hp=1, enemy_attack=0)
            state.hand, state.draw_pile, state.energy = [card.key], ["hidden"], 0
            after = step(state, PlayCard(0))
            document["terminal_examples"].append({"key": card.key, "python_hand": after.hand,
                "enemy_hp": after.enemy_hp, "classification": "official_immediate_victory_correction"})
    if name in ("clothesline", "uppercut", "neutralize"):
        document["terminal_examples"] = []
        for card in (module.CARD, module.UPGRADED):
            state = new_game(deck=(), cards={card.key: card}, enemy_hp=1, enemy_attack=0)
            state.hand, state.energy = [card.key], 2
            after = step(state, PlayCard(0))
            document["terminal_examples"].append({"key": card.key, "python_weak": after.enemy_weak,
                "python_vulnerable": after.enemy_vulnerable, "enemy_hp": after.enemy_hp,
                "classification": "official_immediate_victory_and_token_cleanup_correction"})
    return document


def resource_attack_fixtures(card_definitions, *, reference, miracle_values=(0,),
        poison_values=(0,), enemy_weaks=(0,), dexterities=(0,), player_blocks=(0,), energy_values=(0, 3), gold_values=(0,)):
    """Actual resource-scaled Attack plays and legality, with post-payment Miracle reads."""
    from spire_rl.game import UseMiracle, legal_actions
    cases = []
    for card, miracles, poison, enemy_weak, modifiers, dexterity, block, enemy_block, energy, seed, gold in product(
        card_definitions, miracle_values, poison_values, enemy_weaks,
        ((0, 0, 0), (2, 0, 1), (2, 1, 1), (0, 1, 0)), dexterities, player_blocks, (0, 3), energy_values, (0, 42), gold_values
    ):
        state = new_game(deck=(), cards={card.key: card}, player_hp=10, enemy_hp=100, enemy_attack=0)
        state.hand, state.energy, state.miracles = [card.key], energy, miracles
        state.player_strength, state.player_weak, state.enemy_vulnerable = modifiers
        state.player_dexterity, state.block = dexterity, block
        state.player_gold = gold
        state.enemy_poison, state.enemy_weak, state.enemy_block, state.rng = poison, enemy_weak, enemy_block, RNG(seed)
        played = PlayCard(0) in legal_actions(state)
        raw_after = step(state, PlayCard(0)) if played else state
        # An actual equivalent source action path exposes the post-payment count:
        # convert exactly the shortfall before playing, rather than use Python's
        # automatic-payment pre-payment scaling snapshot.
        prepared = state
        if played:
            for _ in range(max(0, card.cost - energy)):
                prepared = step(prepared, UseMiracle())
        after = step(prepared, PlayCard(0)) if played else state
        cases.append({"key": card.key, "miracles": miracles, "poison": poison, "enemy_weak": enemy_weak,
            "strength": modifiers[0], "weak": modifiers[1], "vulnerable": modifiers[2],
            "dexterity": dexterity, "block": block, "enemy_block": enemy_block, "energy": energy, "gold": gold, "seed": seed, "played": played,
            "classification": "pay_before_resource_scaling_correction" if after.enemy_hp != raw_after.enemy_hp else "python_parity_with_block_cap_correction",
            "after": {"gold": after.player_gold, "hp": after.enemy_hp, "python_automatic_payment_hp": raw_after.enemy_hp, "enemy_block": after.enemy_block, "poison": after.enemy_poison,
                "enemy_weak": after.enemy_weak, "vulnerable": after.enemy_vulnerable, "weak": after.player_weak,
                "block": min(20, after.block), "python_block": after.block, "energy": after.energy,
                "miracles": after.miracles, "hand": after.hand, "discard": after.discard_pile, "rng_state": after.rng.state}})
    return {"schema_version": 1, "reference": reference + "; actual legal_actions/PlayCard; official Block cap correction", "cases": cases}


def defect_basic_fixtures():
    """Project deterministic resource transitions from the shared basic generator."""
    cases = []
    input_fields = ("strength", "weak", "vulnerable", "enemy_block", "block")
    output_fields = ("hp", "block", "energy")
    for name in ("strike_blue", "defend_blue", "melter", "double_energy"):
        for entry in fixtures(name)["cases"]:
            if entry["seed"] != 0:
                continue
            cases.append([
                entry["key"],
                *(entry["before"][field] for field in input_fields),
                *(entry["after"][field] for field in output_fields),
            ])
    return {
        "reference": "scripts.port_basic_card_fixtures.fixtures; seed 0; projected combat resources",
        "cases": cases,
    }


def orb_card_fixtures(names, orb_rows, energies, *, seed=42):
    """Actual solo plays on open boards, with fixed enemy targeting and coupled RNG."""
    from spire_rl.game import ChooseEnemyTarget, legal_actions
    from spire_rl.game.content.board_game.orbs import DARK, FROST, LIGHTNING

    orbs = {"dark": DARK, "frost": FROST, "lightning": LIGHTNING}
    display_types = {definition.key: label for label, definition in orbs.items()}
    draw = [f"draw-{index}" for index in range(1, 6)]
    cases = []

    for name, orb_row, energy in product(names, orb_rows, energies):
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{name}")
        for card in (module.CARD, module.UPGRADED):
            cards = {key: CardDefinition(key, 0, ()) for key in draw}
            cards[card.key] = card
            state = new_game(deck=(), cards=cards, player_hp=10, enemy_hp=40, enemy_attack=0)
            state.hand, state.draw_pile, state.energy = [card.key], draw.copy(), energy
            state.orbs = [orbs[orb] for orb in orb_row]
            state.rng = RNG(seed)
            state.orb_slots = 7

            actions = [action for action in legal_actions(state) if isinstance(action, PlayCard)]
            # Elixir asks for Orb choice after payment. Use the same first available
            # Orb type when projecting a source action, and keep one enemy.
            action = next((action for action in actions if action.x_energy in (None, energy)), None)
            result = step(state, action) if action else state
            while targets := [
                candidate for candidate in legal_actions(result)
                if isinstance(candidate, ChooseEnemyTarget)
            ]:
                assert len(targets) == 1
                result = step(result, targets[0])

            cases.append({
                "card": card.key,
                "orbs": list(orb_row),
                "energy": energy,
                "x": action.x_energy if action else None,
                "legal_x": sorted({value.x_energy for value in actions}) if card.cost == -1 else [],
                "playable": bool(actions),
                "after": {
                    "orbs": sorted(display_types[orb.key] for orb in result.orbs),
                    "hp": result.enemy_hp,
                    "block": result.block,
                    "energy": result.energy,
                    "hand": result.hand,
                    "discard": result.discard_pile,
                    "exhaust": result.exhaust_pile,
                    "draw_count": len(result.draw_pile),
                    "rng": result.rng.state,
                },
            })

    return {"reference": "Python legal_actions and PlayCard, one enemy and open Orb slots", "seed": seed, "cases": cases}


def frozen_defect_card_keys(root):
    """Resolve color from the Python module's source metadata and verify frozen membership."""
    inventory = json.loads((root / "docs/port/python_inventory.json").read_text())
    keys = []
    for path in sorted(inventory["files"]):
        if not path.startswith("spire_rl/game/content/board_game/cards/"):
            continue
        if "cards/BGBlue" not in (root / path).read_text():
            continue
        module = importlib.import_module(path.removesuffix(".py").replace("/", "."))
        keys.extend((module.CARD.key, module.UPGRADED.key))

    if len(keys) != len(set(keys)) or not set(keys).issubset(inventory["catalog"]["cards"]):
        raise ValueError("Defect keys disagree with the frozen card inventory")
    return sorted(keys)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path)
    parser.add_argument("--include-pending-powers", action="store_true")
    parser.add_argument("--resource-attack", action="store_true")
    parser.add_argument("--gold-values", nargs="+", type=int, default=[0])
    parser.add_argument("--compact", action="store_true")
    parser.add_argument("card", choices=("defect_basic", "defect_orbs", "shiv_surrogate", "burst", "double_tap", "hand_of_greed", "mayhem", "establishment", "well_laid_plans", "judgment", "apparition", "deva_form", "fire_breathing", "evolve", "tools_of_the_trade", "nirvana", "panache", "omega", "barricade", "battle_hymn", "combust", "footwork", "anger", "setup", "panacea", "bullet_time", "corruption", "swivel", "madness", "sadistic_nature_card", "juggernaut_card", "a_thousand_cuts_card", "berserk_card", "study_card", "backstab", "foreign_influence", "predator", "dodge_and_roll", "ghostly_armor", "protect", "good_instincts", "swift_strike", "blind", "trip", "limit_break", "strike_red", "strike_green", "strike_watcher", "defend_red", "defend_green", "defend_watcher", "neutralize", "bash", "twin_strike", "pommel_strike", "shrug_it_off", "body_slam", "backflip", "dash", "master_of_strategy", "scrawl", "finesse", "flash_of_steel", "impervious", "clothesline", "uppercut", "bludgeon", "carnage", "inflame", "feel_no_pain_card", "metallicize_card", "demon_form_card", "adrenaline", "rupture", "entrench", "disarm", "terror", "flying_sleeves", "rushdown_card", "mental_fortress_card", "like_water_card", "simmering_fury_card", "foresight_card", "weave", "accuracy_card", "infinite_blades_card", "distraction_card", "noxious_fumes_card", "envenom_card", "leg_sweep"))
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    destination = args.output or root / f"elixir/test/fixtures/{args.card}.json"
    if args.card == "defect_basic":
        data = defect_basic_fixtures()
    elif args.card == "defect_orbs":
        data = orb_card_fixtures(
            ("zap", "dualcast", "recursion", "multi_cast", "coolheaded", "cold_snap",
             "charge_battery", "compile_driver", "barrage", "stack", "blizzard",
             "thunder_strike", "tempest", "fission"),
            ((), ("frost",), ("dark", "frost", "lightning")),
            (0, 3),
        )
        data["inventory_keys"] = frozen_defect_card_keys(root)
        data["orb_slots"] = 7
    elif args.resource_attack:
        module = importlib.import_module(f"spire_rl.game.content.board_game.cards.{args.card}")
        data = resource_attack_fixtures((module.CARD, module.UPGRADED), reference=f"cards.{args.card}", gold_values=args.gold_values)
    else:
        data = fixtures(args.card, include_pending_powers=args.include_pending_powers)
    destination.write_text(json.dumps(data, **({"separators": (",", ":")} if args.compact else {"indent": 2})) + "\n")
