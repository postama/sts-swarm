from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.orbs import LIGHTNING


def test_orb_cap_blocks_channel_only_when_an_empty_slot_remains():
    capped = replace(LIGHTNING, key="capped", max_count_with_empty_slots=1)
    card = CardDefinition("channel", 0, (
        Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=capped),))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                     orb_slots=2, enemy_attack=0)
    state.orbs = [capped]
    blocked = step(state, PlayCard(0))
    assert blocked.orbs == [capped]
    assert blocked.enemy_hp == state.enemy_hp
    full = state.clone()
    full.orb_slots = 1
    allowed = step(full, PlayCard(0))
    assert allowed.orbs == [capped]
    assert allowed.enemy_hp == full.enemy_hp - 2


def test_orb_cap_is_encoded_and_validated():
    capped = replace(LIGHTNING, max_count_with_empty_slots=3)
    assert mechanic_tokens(capped) != mechanic_tokens(LIGHTNING)
    assert any(token.kind == 19 and token.amount > 0 for token in mechanic_tokens(capped))
    with pytest.raises(ValueError):
        replace(LIGHTNING, max_count_with_empty_slots=0)
