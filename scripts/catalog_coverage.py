"""Audit playable board-game modules against a pinned Java source inventory."""

from __future__ import annotations

import argparse
import importlib
import json
import re
import subprocess
from collections import Counter
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
BOARD_GAME = ROOT / "spire_rl/game/content/board_game"
INVENTORY = BOARD_GAME / "source_inventory.json"
SOURCE_COMMIT = "6001b5c26cca103085d9cf36eb44b5f405c52cb9"
KINDS = ("cards", "relics", "potions", "monsters", "powers", "orbs")
MODULE_DIRS = {"cards": "cards", "relics": "relics", "potions": "potions",
               "monsters": "enemies", "powers": "powers", "orbs": "orbs"}
REGISTRIES = {"cards": ("CARDS", "CARD"), "relics": ("RELICS", "RELIC"),
              "potions": ("POTIONS", "POTION"), "monsters": ("ENEMIES", "ENEMY"),
              "powers": ("POWERS", "POWER"), "orbs": ("ORBS", "ORB")}
SOURCE_PATTERN = re.compile(r"\b[Ss]ource:\s*((?:cards|relics|potions|monsters|powers|orbs)/[^\s`]+?\.java)")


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
    INVENTORY.write_text(json.dumps({"source_commit": commit, "files": files},
                                    indent=2) + "\n")


def report() -> dict[str, object]:
    inventory = json.loads(INVENTORY.read_text())
    if inventory["source_commit"] != SOURCE_COMMIT:
        raise ValueError("inventory commit differs from pinned source")
    files = inventory["files"]
    source_paths = set(files)
    if len(source_paths) != len(files):
        raise ValueError("duplicate source path in inventory")
    mapped: dict[str, list[str]] = {}
    missing_provenance: list[str] = []
    unregistered_modules: list[str] = []
    for kind, module_dir in MODULE_DIRS.items():
        package_name = f"spire_rl.game.content.board_game.{module_dir}"
        registry_name, entity_name = REGISTRIES[kind]
        registry = getattr(importlib.import_module(package_name), registry_name)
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
    return {
        "source_commit": SOURCE_COMMIT,
        "source_files": dict(totals),
        "with_playable_module": dict(represented),
        "unmapped_source_paths": [path for path in files if path not in mapped],
        "modules_without_source_citation": missing_provenance,
        "unregistered_modules": unregistered_modules,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--refresh", type=Path, metavar="SOURCE_ROOT",
                        help="rebuild inventory from the pinned source checkout")
    parser.add_argument("--missing", action="store_true",
                        help="list source files without a cited playable module")
    args = parser.parse_args()
    if args.refresh:
        refresh(args.refresh)
    data = report()
    print(f"Source commit: {data['source_commit']}")
    for kind in KINDS:
        total = data["source_files"].get(kind, 0)
        mapped = data["with_playable_module"].get(kind, 0)
        print(f"{kind}: {mapped}/{total} source files have a registered, cited module")
    print(f"Playable modules without source citation: "
          f"{len(data['modules_without_source_citation'])}")
    print(f"Cited modules missing from registry: {len(data['unregistered_modules'])}")
    if args.missing:
        for path in data["unmapped_source_paths"]:
            print(path)
        for path in data["modules_without_source_citation"]:
            print(f"uncited module: {path}")
        for path in data["unregistered_modules"]:
            print(f"unregistered module: {path}")


if __name__ == "__main__":
    main()
