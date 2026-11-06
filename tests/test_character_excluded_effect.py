"""A shared effect can exclude one board-game character."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, Effect, EffectType, RelicDefinition,
                           Target, Trigger, TriggeredEffect, equip_relic,
                           new_game, new_run)


SLOTS = Effect(EffectType.ENSURE_MIN_ORB_SLOTS, 2, Target.SELF,
               excludes_character=BoardGameClass.DEFECT)
RELIC = RelicDefinition("character-exclusion-test", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (SLOTS,)),
), passive_effects=(SLOTS,))


def test_exclusion_applies_to_run_and_combat_effect_resolution() -> None:
    for character, expected in ((BoardGameClass.DEFECT, 0),
                                (BoardGameClass.IRONCLAD, 2)):
        run = new_run((), {}, player_hp=10, orb_slots=0, character=character)
        assert equip_relic(run, RELIC).orb_slots == expected
        combat = new_game(deck=(), cards={}, relics=(RELIC,), orb_slots=0,
                          character=character)
        assert combat.orb_slots == expected


def test_exclusion_has_distinct_semantic_input() -> None:
    tokens = mechanic_tokens(RELIC)
    assert any(token.kind == 313
               and token.excluded_character == BoardGameClass.DEFECT
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(RELIC).shape == (16,)
    with pytest.raises(ValueError, match="excluded character"):
        Effect(EffectType.ENSURE_MIN_ORB_SLOTS, 2, Target.SELF,
               excludes_character="Defect")
