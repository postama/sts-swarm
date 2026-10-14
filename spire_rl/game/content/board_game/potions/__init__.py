"""Playable potion definitions, added after source and simulation checks."""

from ....definitions import PotionDefinition
from .ancient_potion import POTION as ANCIENT_POTION
from .attack_potion import POTION as ATTACK_POTION
from .block_potion import POTION as BLOCK_POTION
from .blood_potion import POTION as BLOOD_POTION
from .cunning_potion import POTION as CUNNING_POTION
from .distilled_chaos import POTION as DISTILLED_CHAOS
from .elixir import POTION as ELIXIR
from .energy_potion import POTION as ENERGY_POTION
from .entropic_brew import POTION as ENTROPIC_BREW
from .explosive_potion import POTION as EXPLOSIVE_POTION
from .fairy_potion import POTION as FAIRY_POTION
from .fear_potion import POTION as FEAR_POTION
from .fire_potion import POTION as FIRE_POTION
from .gamblers_brew import POTION as GAMBLERS_BREW
from .ghost_in_a_jar import POTION as GHOST_IN_A_JAR
from .liquid_memories import POTION as LIQUID_MEMORIES
from .snecko_oil import POTION as SNECKO_OIL
from .skill_potion import POTION as SKILL_POTION
from .steroid_potion import POTION as STEROID_POTION
from .swift_potion import POTION as SWIFT_POTION
from .weak_potion import POTION as WEAK_POTION

POTIONS: dict[str, PotionDefinition] = {
    potion.key: potion for potion in (
        ANCIENT_POTION, ATTACK_POTION, BLOCK_POTION, BLOOD_POTION, CUNNING_POTION,
        DISTILLED_CHAOS, ELIXIR, ENERGY_POTION, ENTROPIC_BREW,
        EXPLOSIVE_POTION, FAIRY_POTION, FEAR_POTION,
        FIRE_POTION, GAMBLERS_BREW, GHOST_IN_A_JAR, LIQUID_MEMORIES,
        SKILL_POTION, SNECKO_OIL, STEROID_POTION,
        SWIFT_POTION, WEAK_POTION,
    )
}
