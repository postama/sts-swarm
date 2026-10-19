"""Enemy starting HP shares the typed HP resource with damage and healing."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EncounterDefinition, EnemyDefinition, Resource


def test_enemy_and_encounter_expose_typed_starting_hp():
    enemy = EnemyDefinition("test", 17, 2)
    encounter = EncounterDefinition("test group", (enemy,), (0,))
    for definition in (enemy, encounter):
        assert any(token.kind == 6 and token.resource == Resource.ENEMY_HP
                   and token.amount == math.log1p(17)
                   for token in mechanic_tokens(definition))
