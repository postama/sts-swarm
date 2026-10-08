import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


_PER_ORB = (Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),
            Effect(EffectType.DRAW_CARDS, 1, Target.SELF))


def _state(effect_type):
    card = CardDefinition("consume", 0, (
        Effect(effect_type, 0, Target.SELF, per_orb_effects=_PER_ORB),))
    filler = CardDefinition("filler", 0, ())
    state = new_game(deck=(card.key, filler.key, filler.key),
                     cards={card.key: card, filler.key: filler},
                     hand_size=1, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [filler.key, filler.key]
    state.discard_pile = []
    state.orbs = [LIGHTNING, FROST]
    return state


def test_remove_all_orbs_counts_before_removing_then_gains_resources():
    state = _state(EffectType.REMOVE_ALL_ORBS)
    result = step(state, PlayCard(0))
    assert result.orbs == []
    assert (result.energy, result.hand) == (state.energy + 2, ["filler", "filler"])
    assert (result.enemy_hp, result.block) == (state.enemy_hp, 0)
    assert state.orbs == [LIGHTNING, FROST]


def test_evoke_all_orbs_resolves_in_order_before_resources():
    state = _state(EffectType.EVOKE_ALL_ORBS)
    state.enemy_block = 1
    result = step(state, PlayCard(0))
    assert result.orbs == []
    assert result.enemy_hp == state.enemy_hp - 1
    assert result.block == 1
    assert (result.energy, len(result.hand)) == (state.energy + 2, 2)


def test_all_orb_operations_encode_resource_relationships_and_evoke_choice():
    removal = _state(EffectType.REMOVE_ALL_ORBS).cards["consume"]
    evoking = _state(EffectType.EVOKE_ALL_ORBS).cards["consume"]
    assert mechanic_tokens(removal) != mechanic_tokens(evoking)
    assert any(token.kind == 20 for token in mechanic_tokens(removal))
    assert any(token.effect_type == EffectType.GAIN_ENERGY for token in mechanic_tokens(removal))
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(evoking).shape == (16,)
    assert Effect(EffectType.EVOKE_ALL_ORBS, 0, Target.SELF).per_orb_effects == ()
    with pytest.raises(ValueError):
        Effect(EffectType.EVOKE_ALL_ORBS, 1, Target.SELF)
    with pytest.raises(ValueError):
        Effect(EffectType.REMOVE_ALL_ORBS, 0, Target.ENEMY)


def test_plain_remove_all_orbs_has_no_evoke_or_per_orb_effects():
    card = CardDefinition("plain-removal", 0, (
        Effect(EffectType.REMOVE_ALL_ORBS, 0, Target.SELF),))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    state.orbs = [LIGHTNING, FROST]
    result = step(state, PlayCard(0))
    assert result.orbs == []
    assert result.enemy_hp == state.enemy_hp
    assert result.energy == state.energy
    tokens = mechanic_tokens(card)
    assert any(token.effect_type == EffectType.REMOVE_ALL_ORBS for token in tokens)
    assert not any(token.kind == 20 for token in tokens)
