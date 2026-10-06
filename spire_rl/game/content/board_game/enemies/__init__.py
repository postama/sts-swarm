"""Playable enemy definitions, added only after source and simulation checks."""

from ....definitions import EnemyDefinition
from .torch_head import ENEMY as TORCH_HEAD
from .spike_slime_small import ENEMY as SPIKE_SLIME_SMALL
from .sneaky_gremlin import ENEMY as SNEAKY_GREMLIN
from .jaw_worm import ENEMY as JAW_WORM

ENEMIES: dict[str, EnemyDefinition] = {
    enemy.key: enemy for enemy in (JAW_WORM, SNEAKY_GREMLIN, SPIKE_SLIME_SMALL, TORCH_HEAD)
}
