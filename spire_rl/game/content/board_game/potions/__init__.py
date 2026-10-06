"""Playable potion definitions, added after source and simulation checks."""

from ....definitions import PotionDefinition

from .block_potion import POTION as BLOCK_POTION

from .energy_potion import POTION as ENERGY_POTION

from .weak_potion import POTION as WEAK_POTION

from .fear_potion import POTION as FEAR_POTION

from .blood_potion import POTION as BLOOD_POTION

from .swift_potion import POTION as SWIFT_POTION

from .fire_potion import POTION as FIRE_POTION

POTIONS: dict[str, PotionDefinition] = {
    potion.key: potion for potion in (BLOCK_POTION, ENERGY_POTION, WEAK_POTION, FEAR_POTION, BLOOD_POTION, SWIFT_POTION, FIRE_POTION,)
}
