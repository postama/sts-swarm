"""Access raw source text without interpreting it as simulator rules."""

import json
from importlib.resources import files
from typing import Any, Literal

CatalogKind = Literal[
    "cards", "monsters", "relics", "potions", "events",
    "powers", "orbs", "characters", "keywords", "ui",
]

_FILES: dict[CatalogKind, str] = {
    "cards": "DefaultMod-Card-Strings.json",
    "monsters": "Bestiary-Monsters.json",
    "relics": "DefaultMod-Relic-Strings.json",
    "potions": "DefaultMod-Potion-Strings.json",
    "events": "DefaultMod-Event-Strings.json",
    "powers": "DefaultMod-Power-Strings.json",
    "orbs": "DefaultMod-Orb-Strings.json",
    "characters": "DefaultMod-Character-Strings.json",
    "keywords": "DefaultMod-Keyword-Strings.json",
    "ui": "DefaultMod-UI-Strings.json",
}


def load_catalog(kind: CatalogKind) -> dict[str, Any] | list[Any]:
    """Return a fresh copy of an upstream English localization/bestiary file.

    These are presentation records, not executable or validated game definitions.
    Monster records contain human-readable move descriptions and ascension variants.
    """
    try:
        name = _FILES[kind]
    except KeyError as error:
        raise ValueError(f"unknown catalog kind: {kind}") from error
    path = files("spire_rl.assets").joinpath(
        "board_game_mod", "resources", "localization", "eng", name
    )
    return json.loads(path.read_text(encoding="utf-8"))
