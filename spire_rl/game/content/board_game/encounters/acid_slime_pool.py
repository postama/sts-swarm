"""Medium Acid Slime summon pool; source: dungeons/BGExordium.java.

The mod shuffles CAL, LCA, ALC, and LAC, draws without replacement, and
refills only after the four patterns are exhausted.
"""

from ....definitions import EnemyVariantPoolDefinition
from ..enemies.acid_slime_medium import VARIANTS


POOL = EnemyVariantPoolDefinition("BGExordium.summonAcidSlime", VARIANTS)
