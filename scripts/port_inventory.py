"""Freeze the Python port scope; registration is not board-game verification."""

import ast
import hashlib
import json
from pathlib import Path

from scripts.catalog_coverage import generated_encounters, registered_catalog

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "docs/port/python_inventory.json"


def snapshot():
    files = {}
    for directory in ("spire_rl/game", "spire_rl/encoding", "tests"):
        for path in sorted((ROOT / directory).rglob("*")):
            if path.suffix not in (".py", ".json", ".md"):
                continue
            source = path.read_bytes()
            entry = {"sha256": hashlib.sha256(source).hexdigest()}
            if path.suffix == ".py":
                tree = ast.parse(source)
                entry["functions"] = [n.name for n in tree.body
                                      if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef))]
                entry["classes"] = {
                    n.name: [child.target.id for child in n.body
                             if isinstance(child, ast.AnnAssign)
                             and isinstance(child.target, ast.Name)]
                    for n in tree.body if isinstance(n, ast.ClassDef)
                }
            files[path.relative_to(ROOT).as_posix()] = entry
    catalog = {kind: sorted(entities) for kind, entities in registered_catalog().items()}
    return {
        "schema_version": 1,
        "scope": "Existing Python implementation, including prototype and mod-only behavior",
        "verification": "unreviewed; registry membership is not rule verification",
        "java_commit": "6001b5c26cca103085d9cf36eb44b5f405c52cb9",
        "catalog": catalog,
        "generated_encounters": [
            {"key": key, "ascension": ascension}
            for key, ascension in sorted(generated_encounters())
        ],
        "files": files,
    }


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    data = json.dumps(snapshot(), indent=2, sort_keys=True) + "\n"
    if args.check:
        if not OUTPUT.exists() or OUTPUT.read_text() != data:
            raise SystemExit("Python scope differs from baseline; review changes explicitly")
    else:
        if OUTPUT.exists():
            raise SystemExit("Refusing to overwrite frozen inventory; review scope changes explicitly")
        OUTPUT.write_text(data)
    print(f"Python inventory {'checked' if args.check else 'written'}: {OUTPUT}")
