from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import RUPTURE
from spire_rl.game.content.board_game.cards.rupture import UPGRADED


def test_rupture_loses_hp_and_grants_strength():
    state = new_game(deck=(RUPTURE.key,), cards={RUPTURE.key: RUPTURE}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.player_hp, result.player_strength, result.energy) == (29, 1, 2)


def test_upgraded_rupture_costs_zero():
    assert RUPTURE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.player_hp, result.player_strength, result.energy) == (29, 1, 3)


def test_rupture_loses_hp_through_block_and_preserves_printed_effect_order():
    for card in (RUPTURE, UPGRADED):
        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
        state.block = 3
        result = step(state, PlayCard(0))
        assert (result.player_hp, result.block, result.player_strength) == (29, 3, 1)
        assert [effect.type for effect in card.effects] == [
            EffectType.GAIN_STRENGTH, EffectType.LOSE_HP]
        tokens = [token for token in mechanic_tokens(card) if token.effect_type]
        assert [token.effect_type for token in tokens] == [
            EffectType.GAIN_STRENGTH, EffectType.LOSE_HP]
        assert [(token.target, token.resource) for token in tokens] == [
            (Target.SELF, Resource.PLAYER_STRENGTH),
            (Target.SELF, Resource.PLAYER_HP)]
