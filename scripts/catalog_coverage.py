"""Audit playable board-game modules against a pinned Java source inventory."""

from __future__ import annotations

import argparse
import ast
import importlib
import json
import re
import subprocess
from collections import Counter
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
BOARD_GAME = ROOT / "spire_rl/game/content/board_game"
INVENTORY = BOARD_GAME / "source_inventory.json"
TRIAGE = BOARD_GAME / "source_triage.json"
GAMEPLAY_GAPS = BOARD_GAME / "known_gameplay_gaps.json"
BEHAVIOR_VERIFICATION = BOARD_GAME / "behavior_verification.json"
SOURCE_COMMIT = "6001b5c26cca103085d9cf36eb44b5f405c52cb9"
KINDS = ("cards", "relics", "potions", "monsters", "powers", "orbs", "events",
         "neow")
MODULE_DIRS = {"cards": "cards", "relics": "relics", "potions": "potions",
               "monsters": "enemies", "powers": "powers", "orbs": "orbs",
               "events": "events"}
REGISTRIES = {"cards": ("CARDS", "CARD"), "relics": ("RELICS", "RELIC"),
              "potions": ("POTIONS", "POTION"), "monsters": ("ENEMIES", "ENEMY"),
              "powers": ("POWERS", "POWER"), "orbs": ("ORBS", "ORB"),
              "events": ("EVENTS", "EVENT")}
SOURCE_PATTERN = re.compile(r"\b[Ss]ource:\s*((?:cards|relics|potions|monsters|powers|orbs|events)/[^\s`]+?\.java)")


def refresh(source_root: Path) -> None:
    commit = subprocess.check_output(
        ["git", "-C", str(source_root), "rev-parse", "HEAD"], text=True,
    ).strip()
    if commit != SOURCE_COMMIT:
        raise ValueError(f"expected pinned commit {SOURCE_COMMIT}, found {commit}")
    java_root = source_root / "src/main/java/BoardGame"
    files = [
        path.relative_to(java_root).as_posix()
        for kind in KINDS
        for path in sorted((java_root / kind).rglob("*.java"))
    ]
    source = (java_root / "BoardGame.java").read_text()
    encounters = []
    for match in re.finditer(r'addMonster\(\s*(?:"([^"]+)"|([A-Za-z]\w*)\.ID)', source):
        if match.group(1):
            encounters.append(match.group(1))
        else:
            class_name = match.group(2)
            sources = list((java_root / "monsters").rglob(f"{class_name}.java"))
            if len(sources) != 1:
                raise ValueError(f"cannot resolve monster ID: {class_name}")
            identifier = re.search(r'\bID\s*=\s*"([^"]+)"', sources[0].read_text())
            if identifier is None:
                raise ValueError(f"missing monster ID: {class_name}")
            encounters.append(identifier.group(1))
    if len(encounters) != len(set(encounters)):
        raise ValueError("duplicate registered encounter")
    INVENTORY.write_text(json.dumps({"source_commit": commit, "files": files,
                                     "encounters": encounters},
                                    indent=2) + "\n")


def registered_catalog() -> dict[str, dict]:
    from spire_rl.game.content.board_game.encounters import ENCOUNTERS

    return {
        "encounters": ENCOUNTERS,
        **{
            kind: getattr(importlib.import_module(f"spire_rl.game.content.board_game.{module_dir}"),
                          REGISTRIES[kind][0])
            for kind, module_dir in MODULE_DIRS.items()
        },
    }


def generated_encounters() -> dict:
    from spire_rl.game.content.board_game.boss_encounters import BOSS_FACTORIES
    from spire_rl.game.content.board_game.encounters import ASCENSION_FACTORIES

    # new_run accepts Ascension levels 0 through 20.
    return {
        (key, ascension): factory(ascension)
        for key, factory in {**BOSS_FACTORIES, **ASCENSION_FACTORIES}.items()
        for ascension in range(21)
    }


def report() -> dict[str, object]:
    inventory = json.loads(INVENTORY.read_text())
    if inventory["source_commit"] != SOURCE_COMMIT:
        raise ValueError("inventory commit differs from pinned source")
    files = inventory["files"]
    encounters = inventory["encounters"]
    from spire_rl.encoding.entity_encoder import DEFAULT_MAX_TOKENS, mechanic_tokens

    catalog = registered_catalog()
    encounter_definitions = catalog["encounters"]
    token_counts = {
        (kind, key): len(mechanic_tokens(entity))
        for kind, registry in catalog.items()
        for key, entity in registry.items()
    }
    variant_token_counts = {
        case: len(mechanic_tokens(entity)) for case, entity in generated_encounters().items()
    }
    if len(encounters) != len(set(encounters)):
        raise ValueError("duplicate registered encounter in inventory")
    unknown_encounters = set(encounter_definitions) - set(encounters)
    if unknown_encounters:
        raise ValueError(f"unregistered encounter definitions: {unknown_encounters}")
    source_paths = set(files)
    if len(source_paths) != len(files):
        raise ValueError("duplicate source path in inventory")
    mapped: dict[str, list[str]] = {}
    missing_provenance: list[str] = []
    unregistered_modules: list[str] = []
    for kind, module_dir in MODULE_DIRS.items():
        package_name = f"spire_rl.game.content.board_game.{module_dir}"
        _, entity_name = REGISTRIES[kind]
        registry = catalog[kind]
        for module in sorted((BOARD_GAME / module_dir).glob("*.py")):
            if module.name == "__init__.py":
                continue
            module_path = str(module.relative_to(ROOT))
            cited_paths = tuple(dict.fromkeys(
                match.group(1) for match in SOURCE_PATTERN.finditer(module.read_text())))
            if not cited_paths:
                missing_provenance.append(module_path)
                continue
            for path in cited_paths:
                if path not in source_paths or not path.startswith(kind + "/"):
                    raise ValueError(f"unknown source path {path} in {module}")
            content_module = importlib.import_module(f"{package_name}.{module.stem}")
            entity = getattr(content_module, entity_name, None)
            if kind == "cards" and entity:
                variants = (entity, entity.upgrade)
            elif kind == "monsters" and entity:
                variants = getattr(content_module, "VARIANTS", (entity,))
                if entity not in variants:
                    unregistered_modules.append(module_path)
                    continue
            else:
                variants = (entity,)
            if entity is None or any(
                variant is not None and registry.get(variant.key) is not variant
                for variant in variants
            ):
                unregistered_modules.append(module_path)
                continue
            for path in cited_paths:
                mapped.setdefault(path, []).append(module_path)
    totals = Counter(path.split("/", 1)[0] for path in files)
    represented = Counter(path.split("/", 1)[0] for path in mapped)
    triage = json.loads(TRIAGE.read_text())
    if triage["source_commit"] != SOURCE_COMMIT:
        raise ValueError("triage commit differs from pinned source")
    diagnostic_encounters = triage.get("diagnostic_encounters", {})
    if (not isinstance(diagnostic_encounters, dict)
            or any(key not in encounters or key in encounter_definitions
                   or not isinstance(reason, str) or not reason
                   for key, reason in diagnostic_encounters.items())):
        raise ValueError("invalid diagnostic encounter triage")
    triaged: dict[str, str] = {}
    for category in ("support", "disabled", "shared"):
        for path, reason in triage[category].items():
            if path not in source_paths or path in mapped or path in triaged:
                raise ValueError(f"stale or duplicate source triage: {path}")
            if not isinstance(reason, str) or not reason:
                raise ValueError(f"source triage needs evidence: {path}")
            if category == "shared" and not (ROOT / reason).is_file():
                raise ValueError(f"shared source evidence is missing: {reason}")
            triaged[path] = category
    partial = triage.get("partial", {})
    if (not isinstance(partial, dict)
            or any(path not in source_paths or path in mapped or path in triaged
                   or not isinstance(detail, dict)
                   or not isinstance(detail.get("evidence"), str)
                   or not (ROOT / detail["evidence"]).is_file()
                   or not isinstance(detail.get("remaining"), str)
                   or not detail["remaining"]
                   for path, detail in partial.items())):
        raise ValueError("partial source evidence must cite an existing file and remaining work")
    unmapped = [path for path in files if path not in mapped]
    pending = [path for path in unmapped if path not in triaged]
    gaps = json.loads(GAMEPLAY_GAPS.read_text())
    if (gaps.get("source_commit") != SOURCE_COMMIT
            or not isinstance(gaps.get("gaps"), dict)
            or any(path not in mapped or not isinstance(reason, str) or not reason
                   for path, reason in gaps["gaps"].items())):
        raise ValueError("known gameplay gaps need mapped source paths and evidence")
    verification = json.loads(BEHAVIOR_VERIFICATION.read_text())
    reviewed = verification.get("reviewed")
    if verification.get("source_commit") != SOURCE_COMMIT or not isinstance(reviewed, dict):
        raise ValueError("behavior verification must use the pinned source commit")
    test_functions: dict[str, set[str]] = {}
    for path, node_ids in reviewed.items():
        if path not in mapped or not isinstance(node_ids, list) or not node_ids:
            raise ValueError(f"behavior review needs a mapped source and tests: {path}")
        for node_id in node_ids:
            if not isinstance(node_id, str) or node_id.count("::") != 1:
                raise ValueError(f"invalid behavior test node: {node_id}")
            test_path, function = node_id.split("::")
            if (not test_path.startswith("tests/test_")
                    or ".." in Path(test_path).parts
                    or not function.startswith("test_")):
                raise ValueError(f"invalid behavior test node: {node_id}")
            if test_path not in test_functions:
                source = ROOT / test_path
                if not source.is_file():
                    raise ValueError(f"missing behavior test file: {test_path}")
                test_functions[test_path] = {
                    node.name for node in ast.parse(source.read_text()).body
                    if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef))
                }
            if function not in test_functions[test_path]:
                raise ValueError(f"missing behavior test function: {node_id}")
    largest = max(token_counts, key=token_counts.__getitem__)
    return {
        "source_commit": SOURCE_COMMIT,
        "known_gameplay_gaps": gaps["gaps"],
        "reviewed_behavior_paths": reviewed,
        "source_files": dict(totals),
        "with_playable_module": dict(represented),
        "unmapped_source_paths": unmapped,
        "pending_source_paths": pending,
        "triaged_source_paths": triaged,
        "partially_implemented_source_paths": partial,
        "triage_counts": dict(Counter(triaged.values())),
        "modules_without_source_citation": missing_provenance,
        "unregistered_modules": unregistered_modules,
        "registered_encounters": len(encounters),
        "gameplay_encounters": len(encounters) - len(diagnostic_encounters),
        "diagnostic_encounters": diagnostic_encounters,
        "playable_encounters": len(encounter_definitions),
        "registered_encoder_definitions": len(token_counts),
        "encoder_token_limit": DEFAULT_MAX_TOKENS,
        "largest_encoder_definition": (*largest, token_counts[largest]),
        "encoder_overflows": [
            (kind, key, count) for (kind, key), count in sorted(token_counts.items())
            if count > DEFAULT_MAX_TOKENS
        ],
        "generated_encoder_encounters": len(variant_token_counts),
        "largest_generated_encoder_encounter": max(variant_token_counts.values(), default=0),
        "generated_encoder_overflows": [
            (key, ascension, count)
            for (key, ascension), count in sorted(variant_token_counts.items())
            if count > DEFAULT_MAX_TOKENS
        ],
        "pending_encounter_keys": [key for key in encounters
                                   if key not in encounter_definitions
                                   and key not in diagnostic_encounters],
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--refresh", type=Path, metavar="SOURCE_ROOT",
                        help="rebuild inventory from the pinned source checkout")
    parser.add_argument("--missing", action="store_true",
                        help="list pending source files after conservative triage")
    parser.add_argument("--all-unmapped", action="store_true",
                        help="list every source file without a cited playable module")
    args = parser.parse_args()
    if args.refresh:
        refresh(args.refresh)
    data = report()
    print(f"Source commit: {data['source_commit']}")
    for kind in KINDS:
        total = data["source_files"].get(kind, 0)
        mapped = data["with_playable_module"].get(kind, 0)
        print(f"{kind}: {mapped}/{total} source files have a registered, cited module")
    print(f"encounters: {data['playable_encounters']}/{data['gameplay_encounters']} "
          "gameplay groups have a playable definition "
          f"({len(data['diagnostic_encounters'])} diagnostic registration)")
    print(f"Playable modules without source citation: "
          f"{len(data['modules_without_source_citation'])}")
    print(f"Cited modules missing from registry: {len(data['unregistered_modules'])}")
    print(f"Pending source files after triage: {len(data['pending_source_paths'])}")
    print(f"Partially implemented pending files: "
          f"{len(data['partially_implemented_source_paths'])}")
    print(f"Known gameplay gaps in mapped files: {len(data['known_gameplay_gaps'])}")
    print(f"Source files with curated behavior reviews: "
          f"{len(data['reviewed_behavior_paths'])}/"
          f"{sum(data['with_playable_module'].values())} mapped source files")
    print("Triaged source files: " + ", ".join(
        f"{kind}={data['triage_counts'].get(kind, 0)}"
        for kind in ("shared", "support", "disabled")))
    kind, key, count = data["largest_encoder_definition"]
    print(f"Encoder token budget across {data['registered_encoder_definitions']} registered "
          f"definitions: peak {count}/{data['encoder_token_limit']} ({kind}: {key})")
    for kind, key, count in data["encoder_overflows"]:
        print(f"Encoder token overflow: {kind}: {key} ({count} tokens)")
    print(f"Encoder token budget across {data['generated_encoder_encounters']} generated "
          f"encounter and Ascension combinations: peak "
          f"{data['largest_generated_encoder_encounter']}/{data['encoder_token_limit']}")
    for key, ascension, count in data["generated_encoder_overflows"]:
        print(f"Encoder token overflow: {key} at Ascension {ascension} ({count} tokens)")
    if args.missing:
        for path in data["pending_source_paths"]:
            print(path)
        for key in data["pending_encounter_keys"]:
            print(f"encounter: {key}")
    if args.all_unmapped:
        for path in data["unmapped_source_paths"]:
            print(path)
        for path in data["modules_without_source_citation"]:
            print(f"uncited module: {path}")
        for path in data["unregistered_modules"]:
            print(f"unregistered module: {path}")


if __name__ == "__main__":
    main()
