"""City Healer summon pool; source: dungeons/BGTheCity.java.

The mod shuffles H2S and 2SH and draws both before refilling.
"""

from ....definitions import EnemyVariantPoolDefinition
from ..enemies.healer import VARIANTS


POOL = EnemyVariantPoolDefinition("BGTheCity.summonHealer", VARIANTS)
