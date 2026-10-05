"""Copy raw content resources from a checked-out StSBoardGameMod repository.

Usage: python scripts/import_board_game_assets.py /path/to/StSBoardGameMod
No Java behavior or mechanics are translated by this script.
"""

import argparse
import hashlib
import json
import shutil
import subprocess
from pathlib import Path

SOURCE_URL = "https://github.com/LuaViper/StSBoardGameMod"
RUNTIME_EXTENSIONS = {".png", ".json", ".atlas", ".scml"}


def import_assets(source: Path, destination: Path) -> dict:
    resources = source / "src/main/resources/BoardGameResources"
    if not (source / "LICENSE").is_file() or not resources.is_dir():
        raise ValueError("source is not a StSBoardGameMod checkout")
    commit = subprocess.check_output(
        ["git", "-C", str(source), "rev-parse", "HEAD"], text=True
    ).strip()
    entries = []
    for item in sorted(resources.rglob("*")):
        if not item.is_file() or item.suffix.lower() not in RUNTIME_EXTENSIONS:
            continue
        relative = item.relative_to(resources)
        output = destination / "resources" / relative
        output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(item, output)
        data = output.read_bytes()
        entries.append({
            "path": str(Path("resources") / relative),
            "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
        })
    shutil.copyfile(source / "LICENSE", destination / "LICENSE")
    catalog_dir = destination / "resources/localization/eng"
    catalogs = {}
    for name in sorted(catalog_dir.glob("*.json")):
        data = json.loads(name.read_text(encoding="utf-8"))
        catalogs[name.name] = len(data["monsters"]) if name.name == "Bestiary-Monsters.json" else len(data)
    manifest = {
        "source": SOURCE_URL,
        "commit": commit,
        "scope": "Upstream runtime images and English localization/bestiary records; no Java behavior",
        "catalog_counts": catalogs,
        "files": entries,
    }
    (destination / "manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    return manifest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    args = parser.parse_args()
    target = Path(__file__).resolve().parents[1] / "spire_rl/assets/board_game_mod"
    result = import_assets(args.source.resolve(), target)
    print(f"Imported {len(result['files'])} files from {result['commit']}")
