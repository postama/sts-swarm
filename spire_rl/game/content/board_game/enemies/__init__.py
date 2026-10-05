"""Playable enemy definitions, added only after source and simulation checks."""

from ....definitions import EnemyDefinition
from .torch_head import ENEMY as TORCH_HEAD

ENEMIES: dict[str, EnemyDefinition] = {TORCH_HEAD.key: TORCH_HEAD}
