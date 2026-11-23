"""Compare frozen non-Defect card scope with an exported Elixir registry.

Reads Python definitions/docstrings only, never Java files. Registry membership
is a progress signal, not proof of behavior or official-rule verification.
"""
import argparse
import ast
from dataclasses import fields, is_dataclass
import importlib
import json
from pathlib import Path

from spire_rl.game import CardDefinition, PowerDefinition

ROOT = Path(__file__).resolve().parents[1]


def associated_powers(card):
    powers, seen = {}, set()

    def visit(value):
        if isinstance(value, (tuple, list)):
            for child in value:
                visit(child)
        elif is_dataclass(value) and id(value) not in seen:
            seen.add(id(value))
            if isinstance(value, PowerDefinition):
                powers[value.key] = value
            for field in fields(value):
                visit(getattr(value, field.name))

    visit(card)
    return set(powers)


def audit(registry, inventory):
    frozen = set(inventory["catalog"]["cards"])
    represented, excluded, entities, powers = set(), set(), [], set()
    directory = ROOT / "spire_rl/game/content/board_game/cards"
    for path in sorted(directory.glob("*.py")):
        if path.stem == "__init__":
            continue
        doc = ast.get_docstring(ast.parse(path.read_text())) or ""
        module = importlib.import_module("spire_rl.game.content.board_game.cards." + path.stem)
        card = getattr(module, "CARD", None)
        if not isinstance(card, CardDefinition):
            continue
        variants = {card.key}
        upgraded = getattr(module, "UPGRADED", None)
        if isinstance(upgraded, CardDefinition):
            variants.add(upgraded.key)
        if card.upgrade is not None:
            variants.add(card.upgrade.key)
        variants &= frozen
        represented |= variants
        if "/BGBlue/" in doc:
            excluded |= variants
            continue
        powers |= associated_powers(card)
        powers |= associated_powers(upgraded) if isinstance(upgraded, CardDefinition) else set()
        missing = sorted(variants - set(registry["cards"]))
        if missing:
            entities.append({"module": path.stem, "missing_keys": missing})

    return {
        "scope": "frozen cards; Defect classified by existing Python module provenance, without reading Java",
        "missing_card_modules": entities,
        "missing_card_keys": sorted(frozen - excluded - set(registry["cards"])),
        "unclassified_frozen_card_keys": sorted(frozen - represented),
        "associated_power_keys_absent_from_registry": sorted(powers - set(registry["powers"])),
        "qualification": "Exact-key comparison requires review of intentional aliases; registration does not establish implementation, tests, or printed verification.",
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--registry", type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps(audit(json.loads(args.registry.read_text()),
        json.loads((ROOT / "docs/port/python_inventory.json").read_text())), indent=2))
