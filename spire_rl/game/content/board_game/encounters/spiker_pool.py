"""Beyond Spiker summon pool; source: dungeons/BGTheBeyond.java.

The mod shuffles 2T and T2 and draws both before refilling.
"""

from ....definitions import EnemyVariantPoolDefinition
from ..enemies.spiker import VARIANTS


POOL = EnemyVariantPoolDefinition("BGTheBeyond.summonSpiker", VARIANTS)
