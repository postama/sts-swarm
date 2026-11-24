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


def metadata_audit(registry, inventory):
    """Audit definition properties; differences need source/rule review, never auto-correction."""
    definitions = registry.get("definitions")
    if definitions is None:
        return {"status": "not_checked", "reason": "export registry.definitions using Codec.encode_card"}
    frozen = set(inventory["catalog"]["cards"])
    checked, differences = set(), []
    flags = ("playable", "copyable", "replayable", "copyable_by_history", "ethereal", "retain", "recoverable_from_exhaust", "purgeable")
    for path in sorted((ROOT / "spire_rl/game/content/board_game/cards").glob("*.py")):
        if path.stem == "__init__":
            continue
        doc = ast.get_docstring(ast.parse(path.read_text())) or ""
        if "/BGBlue/" in doc:
            continue
        module = importlib.import_module("spire_rl.game.content.board_game.cards." + path.stem)
        base = getattr(module, "CARD", None)
        if not isinstance(base, CardDefinition):
            continue
        variants = [base, getattr(module, "UPGRADED", None), base.upgrade]
        for card in variants:
            if not isinstance(card, CardDefinition) or card.key not in frozen or card.key in checked or card.key not in definitions:
                continue
            checked.add(card.key)
            native = definitions[card.key]
            expected = {flag: getattr(card, flag) for flag in flags}
            expected.update(kind=card.kind.name.lower(), contains_strike=card.strike, tags=sorted(tag.name.lower() for tag in card.tags),
                exhaust_destination="supply" if card.purge_on_exhaust else "exhaust",
                destination="powers" if card.power else "exhaust" if card.exhaust else "draw" if card.rebound else "discard")
            color = next((name for group, name in (("/BGRed/", "ironclad"), ("/BGGreen/", "silent"), ("/BGPurple/", "watcher")) if group in doc), None)
            expected["character"] = color
            if card.rarity is not None:
                expected["rarity"] = card.rarity.name.lower()
            for field, value in expected.items():
                if native.get(field) != value:
                    differences.append({"key": card.key, "module": path.stem, "field": field, "python": value, "elixir": native.get(field)})
            cost = native.get("printed_cost")
            expected_cost = "x" if card.cost == -1 else card.cost
            native_cost = "x" if cost and cost.get("op") == "x_cost" else cost.get("value") if cost and cost.get("op") == "literal" else None
            if native_cost != expected_cost:
                differences.append({"key": card.key, "module": path.stem, "field": "printed_cost", "python": expected_cost, "elixir": native_cost})
            if card.cost == -1:
                native_minimum = native.get("cost", {}).get("minimum", {}).get("value")
                if native_minimum != card.min_x_energy:
                    differences.append({"key": card.key, "module": path.stem, "field": "min_x_energy", "python": card.min_x_energy, "elixir": native_minimum})
            callback_events = {"on_draw_effects": ("on_draw", "card_drawn"),
                "on_exhaust_effects": (None, "card_exhausted"),
                "on_manual_discard_effects": (None, "manual_card_discarded"),
                "on_scry_discard_effects": ("on_scry_discard", None),
                "end_turn_effects": (None, "card_turn_end"),
                "on_master_deck_remove_effects": ("on_master_deck_remove", None)}
            events = {trigger["event"] for trigger in native.get("intrinsic", [])}
            for field, (direct, event) in callback_events.items():
                expected_callback = bool(getattr(card, field))
                native_callback = bool(native.get(direct)) if direct else False
                native_callback = native_callback or (event in events if event else False)
                if expected_callback != native_callback:
                    differences.append({"key": card.key, "module": path.stem, "field": field + "_presence", "python": expected_callback, "elixir": native_callback})

            expected_upgrade = card.upgrade.key if card.upgrade else None
            native_upgrade = native.get("upgrade", {}).get("key") if native.get("upgrade") else None
            if native_upgrade != expected_upgrade:
                differences.append({"key": card.key, "module": path.stem, "field": "upgrade", "python": expected_upgrade, "elixir": native_upgrade})
    return {"status": "checked", "checked_card_keys": len(checked),
        "fields": list(flags) + ["kind", "contains_strike", "tags", "character", "explicit_source_rarity", "destination", "exhaust_destination", "printed_cost", "upgrade", "min_x_energy", "six_callback_presence_checks"],
        "differences": differences,
        "qualification": "Field parity is not behavioral/rule verification. Differences may be intentional written-rule corrections and require review."}


def audit(registry, inventory):
    frozen = set(inventory["catalog"]["cards"])
    approved = set(json.loads((ROOT / "docs/port/scope_exclusions.json").read_text())["card_keys"])
    if not approved <= frozen:
        raise ValueError("approved scope exclusion is absent from frozen inventory")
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
        variants -= approved
        if not variants:
            continue
        powers |= associated_powers(card)
        powers |= associated_powers(upgraded) if isinstance(upgraded, CardDefinition) else set()
        missing = sorted(variants - set(registry["cards"]))
        if missing:
            entities.append({"module": path.stem, "missing_keys": missing})

    return {
        "scope": "frozen cards; Defect classified by existing Python module provenance, without reading Java",
        "counts": {
            "frozen_card_keys": len(frozen),
            "excluded_defect_card_keys": len(excluded),
            "excluded_reference_card_keys": len(approved),
            "required_non_defect_card_keys": len(frozen - excluded - approved),
            "registered_required_card_keys": len((frozen - excluded - approved) & set(registry["cards"])),
            "required_associated_power_keys": len(powers),
            "registered_required_associated_power_keys": len(powers & set(registry["powers"])),
        },
        "excluded_reference_card_keys": sorted(approved),
        "missing_card_modules": entities,
        "missing_card_keys": sorted(frozen - excluded - approved - set(registry["cards"])),
        "unclassified_frozen_card_keys": sorted(frozen - represented),
        "associated_power_keys_absent_from_registry": sorted(powers - set(registry["powers"])),
        "definition_metadata": metadata_audit(registry, inventory),
        "qualification": "Exact-key comparison requires review of intentional aliases; registration does not establish implementation, tests, or printed verification.",
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--registry", type=Path, required=True)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    report = audit(json.loads(args.registry.read_text()),
        json.loads((ROOT / "docs/port/python_inventory.json").read_text()))
    rendered = json.dumps(report, indent=2) + "\n"
    if args.output:
        args.output.write_text(rendered)
    else:
        print(rendered, end="")
