"""Medium Spike Slime summon pool; source: dungeons/BGExordium.java.

The mod shuffles 2DV, V2D, DV2, and VD2, drawing without replacement.
"""

from ....definitions import EnemyVariantPoolDefinition
from ..enemies.spike_slime_medium import VARIANTS


POOL = EnemyVariantPoolDefinition("BGExordium.summonSpikeSlime", VARIANTS)
