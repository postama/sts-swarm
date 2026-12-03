"""Account for every frozen inventory category using a live Elixir registry export."""

import argparse
from collections import Counter
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PORT = ROOT / "docs/port"
BOARD_GAME = ROOT / "spire_rl/game/content/board_game"

# A registry key can be implemented by an owner-bound rule or typed resource
# without an entry in the generic Powers registry.
POWER_MAPPINGS = {
    "BGAkabeko": ("relics/akabeko.ex", "Active relic ability", "relic_test.exs"),
    "BGMetallicize2Power": ("relics/frozen_core.ex", "Provisional one-Block Frozen Core trigger", "combat_item_replay_test.exs"),
    "BGOneTurnRetain Cards": ("relics/runic_pyramid.ex", "End-turn Retain selection", "combat_item_replay_test.exs"),
    "BGPoison": ("poison.ex", "Shared bounded Poison resource", "poison_test.exs"),
    "BGPoisonProccerPower": ("poison.ex", "Single selectable Poison timing window", "poison_test.exs"),
    "BGTrigger2DieAbilityPower": ("relics/nilrys_codex.ex", "Explicit pre-play die-copy choice", "die_ability_copy_test.exs"),
    "BGTriggerAnyDieAbilityPower": ("relics/loaded_die.ex; relics/dollys_mirror.ex", "Explicit pre-play die-copy choice", "die_ability_copy_test.exs"),
    "BGTriggerCharonsAshesPower": ("relics/charons_ashes.ex", "Optional start-window Exhaust and non-Attack damage", "die_ability_copy_test.exs"),
    "BGUncappedStrengthPower": ("powers/curiosity.ex; monsters/awakened.ex", "Source-qualified live hit bonus and separate capped Strength", "monster_catalog_test.exs"),
    "BGVulnerable": ("status.ex", "Typed Vulnerable token", "status_test.exs"),
    "BGWeakened": ("status.ex", "Typed Weak token", "status_test.exs"),
    "BoardGame:BGBufferPower": ("hp_loss_guard.ex; cards/buffer.ex", "Finite guard on the physical Buffer copy", "hp_loss_guard_test.exs"),
}
FACING_REFERENCES = {
    "BGShieldSpear_Shield": "row-specific Facing decision",
    "BGShieldSpear_Spear": "row-specific Facing decision",
}
RETIRED_KEYS = {
    "monsters": {"BGSlaverBoss_a2": "Ascension 2 lowers max HP and keeps the A1 Elite lineup"},
}
MAX_PRINTED_ASCENSION = 13
CORE = {"actions.py", "definitions.py", "engine.py", "rng.py", "state.py"}


def family(filename):
    path = Path(filename)
    match path.parts:
        case ("tests", _):
            return "python_reference_tests"
        case ("spire_rl", "encoding", "__init__.py"):
            return "python_api_only"
        case ("spire_rl", "encoding", _):
            return "model_reference"
        case ("spire_rl", "game", "content", "board_game", "boss_encounters.py" | "encounter_rewards.py"):
            return "board_game_encounter_sources"
        case ("spire_rl", "game", "content", "board_game", _, *_):
            if path.suffix != ".py":
                return "provenance_and_known_gaps"
            return "board_game_definitions"
        case ("spire_rl", "game", "content", "cards.py" | "relics.py" | "scenarios.py"):
            return "prototype_content"
        case ("spire_rl", "game", "content", "__init__.py") | ("spire_rl", "game", "__init__.py"):
            return "python_api_only"
        case ("spire_rl", "game", name) if name in CORE:
            return "combat_and_primitives"
        case ("spire_rl", "game", name) if name in {
            "act_keys.py", "act_reward_shuffle.py", "ascension_boss.py", "ascension_start.py",
            "boss_relic_deck.py", "campfire.py", "card_rarity_catalog.py", "card_reward_source.py",
            "colorless_reward_deck.py", "combat_rewards.py", "curse_deck.py", "daily_modifiers.py",
            "encounter_deck.py", "event_deck.py", "neow.py", "normal_reward_deck.py",
            "potion_deck.py", "rare_reward_deck.py", "relic_deck.py", "run.py", "run_map.py",
            "shop.py", "shop_prices.py",
        }:
            return "run_and_decks"
        case _:
            raise ValueError(f"Unclassified frozen source entry {filename}")


def audit(inventory, registry):
    def pairs(rows):
        return {(row["key"], row["ascension"]) for row in rows}

    families = Counter(family(filename) for filename in inventory["files"])
    catalog = {}
    for kind, keys in inventory["catalog"].items():
        frozen, native = set(keys), set(registry[kind])
        resolved = POWER_MAPPINGS if kind == "powers" else FACING_REFERENCES if kind == "cards" else {}
        absent = frozen - native
        retired = RETIRED_KEYS.get(kind, {})
        classified = resolved.keys() | retired.keys()
        if classified - absent:
            raise ValueError(f"Remove stale {kind} classifications: {sorted(classified - absent)}")
        catalog[kind] = {
            "frozen": len(frozen), "exact_keys": len(frozen & native),
            "represented_elsewhere": {key: resolved[key] for key in sorted(absent & resolved.keys())},
            "retired": {key: retired[key] for key in sorted(absent & retired.keys())},
            "unclassified": sorted(absent - classified),
            "native_only": sorted(native - frozen),
        }

    frozen_cases = pairs(inventory["generated_encounters"])
    native_cases = pairs(registry["generated_encounters"])
    retired_cases = {pair for pair in frozen_cases if pair[1] > MAX_PRINTED_ASCENSION}
    return {
        "schema_version": 1,
        "source_file_families": dict(families),
        "source_files": len(inventory["files"]),
        "top_level_functions": sum(len(entry.get("functions", ())) for entry in inventory["files"].values()),
        "top_level_classes": sum(len(entry.get("classes", ())) for entry in inventory["files"].values()),
        "catalog": catalog,
        "generated_encounters": {
            "frozen": len(frozen_cases), "exact_key_level_pairs": len(frozen_cases & native_cases),
            "missing": sorted(frozen_cases - native_cases - retired_cases),
            "retired": sorted(retired_cases),
            "native_only": sorted(native_cases - frozen_cases),
        },
        "preserved_gap_records": len(json.loads((BOARD_GAME / "known_gameplay_gaps.json").read_text())["gaps"]),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--registry", required=True, type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    inventory = json.loads((PORT / "python_inventory.json").read_text())
    result = audit(inventory, json.loads(args.registry.read_text()))
    path = PORT / "scope_audit.json"
    rendered = json.dumps(result, indent=2, sort_keys=True) + "\n"
    if args.check:
        if not path.exists() or path.read_text() != rendered:
            raise SystemExit("Elixir scope audit differs from the recorded inventory reconciliation")
    else:
        path.write_text(rendered)
    if any(row["unclassified"] for row in result["catalog"].values()) or result["generated_encounters"]["missing"]:
        raise SystemExit("The audit found an unclassified registry key or missing generated encounter")
    print(f"Audited {result['source_files']} frozen files and all catalog keys: {path}")


if __name__ == "__main__":
    main()
