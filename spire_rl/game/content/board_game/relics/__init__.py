"""Playable relic definitions, added only after source and simulation checks."""

from ....definitions import RelicDefinition
from .anchor import RELIC as ANCHOR
from .black_blood import RELIC as BLACK_BLOOD
from .blood_vial import RELIC as BLOOD_VIAL
from .burning_blood import RELIC as BURNING_BLOOD
from .lantern import RELIC as LANTERN
from .mutagenic_strength import RELIC as MUTAGENIC_STRENGTH

RELICS: dict[str, RelicDefinition] = {
    relic.key: relic for relic in (ANCHOR, BLACK_BLOOD, BLOOD_VIAL, BURNING_BLOOD,
                                   LANTERN, MUTAGENIC_STRENGTH)
}
