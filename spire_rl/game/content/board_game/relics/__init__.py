"""Playable relic definitions, added only after source and simulation checks."""

from ....definitions import RelicDefinition
from .anchor import RELIC as ANCHOR
from .blood_vial import RELIC as BLOOD_VIAL
from .burning_blood import RELIC as BURNING_BLOOD
from .lantern import RELIC as LANTERN

RELICS: dict[str, RelicDefinition] = {
    relic.key: relic for relic in (ANCHOR, BLOOD_VIAL, BURNING_BLOOD, LANTERN)
}
