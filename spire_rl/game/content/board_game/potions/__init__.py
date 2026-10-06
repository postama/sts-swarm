"""Playable potion definitions, added after source and simulation checks."""

from ....definitions import PotionDefinition

from .block_potion import POTION as BLOCK_POTION

from .energy_potion import POTION as ENERGY_POTION

POTIONS: dict[str, PotionDefinition] = {
    potion.key: potion for potion in (BLOCK_POTION, ENERGY_POTION,)
}
