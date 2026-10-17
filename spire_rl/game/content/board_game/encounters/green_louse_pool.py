"""Green Louse summon pool; source: dungeons/BGExordium.java.

The mod shuffles 1W2 and 21W, drawing each once before refilling.
"""

from ....definitions import EnemyVariantPoolDefinition
from ..enemies.green_louse import VARIANTS


POOL = EnemyVariantPoolDefinition("BGExordium.summonGreenLouse", VARIANTS)
