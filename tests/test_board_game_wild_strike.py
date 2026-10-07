from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, WILD_STRIKE
from spire_rl.game.definitions import EffectType


def test_wild_strike_and_upgrade_damage_then_dazed_on_draw_top():
    assert CARDS[WILD_STRIKE.key] is WILD_STRIKE
    assert CARDS[WILD_STRIKE.upgrade.key] is WILD_STRIKE.upgrade
    for card, damage in ((WILD_STRIKE, 3), (WILD_STRIKE.upgrade, 4)):
        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                         enemy_hp=8, enemy_attack=0)
        after = step(state, PlayCard(0))
        assert after.enemy_hp == 8 - damage
        assert after.draw_pile == ["BGDazed"]
        assert after.cards["BGDazed"].playable is False
        assert state.enemy_hp == 8


def test_wild_strike_encoding_includes_damage_and_generated_status():
    tokens = mechanic_tokens(WILD_STRIKE)
    assert [token.effect_type for token in tokens if token.kind == 5][:2] == [
        EffectType.DEAL_DAMAGE, EffectType.ADD_TO_DRAW_TOP]
    assert any(token.kind == 12 for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(WILD_STRIKE).shape == (16,)
