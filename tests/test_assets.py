import json
import hashlib
from importlib.resources import files

import pytest

from spire_rl.assets import load_catalog


def test_imported_catalogs_are_available_and_uninterpreted():
    cards = load_catalog("cards")
    relics = load_catalog("relics")
    monsters = load_catalog("monsters")
    assert len(cards) == 297
    assert len(relics) == 91
    assert len(monsters["monsters"]) == 60
    assert cards["BoardGame:BGDefend_R"]["NAME"] == "Defend"
    assert monsters["monsters"][0]["ai"]  # Raw ascension/move text is retained.


def test_catalog_load_returns_independent_data():
    first = load_catalog("cards")
    first.clear()
    assert len(load_catalog("cards")) == 297
    with pytest.raises(ValueError):
        load_catalog("not_a_catalog")


def test_manifest_tracks_all_copied_files():
    root = files("spire_rl.assets").joinpath("board_game_mod")
    manifest = json.loads(root.joinpath("manifest.json").read_text())
    assert manifest["commit"] == "6001b5c26cca103085d9cf36eb44b5f405c52cb9"
    assert len(manifest["files"]) == 185
    assert all(
        root.joinpath(item["path"]).is_file()
        and hashlib.sha256(root.joinpath(item["path"]).read_bytes()).hexdigest() == item["sha256"]
        for item in manifest["files"]
    )
    assert root.joinpath("LICENSE").is_file()
