"""City Byrd summon pool; source: dungeons/BGTheCity.java.

The mod draws S13, S31, and 31S without replacement before refilling.
"""

from ....definitions import EnemyVariantPoolDefinition
from ..enemies.byrd import VARIANTS


POOL = EnemyVariantPoolDefinition("BGTheCity.summonByrd", VARIANTS[:3])
