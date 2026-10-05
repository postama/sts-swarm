"""Playable relic definitions, added only after source and simulation checks."""

from ....definitions import RelicDefinition
from .anchor import RELIC as ANCHOR

RELICS: dict[str, RelicDefinition] = {ANCHOR.key: ANCHOR}
