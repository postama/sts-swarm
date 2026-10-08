from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import ANGER, CARDS


def test_anger_deals_damage_and_rebounds_to_draw_top():
    for key, expected_damage in ((ANGER.key, 1), (ANGER.upgraded().key, 2)):
        state = new_game(deck=(key,), cards=CARDS, hand_size=1)
        played = step(state, PlayCard(0))
        assert played.enemy_hp == state.enemy_hp - expected_damage
        assert played.energy == state.energy
        assert played.draw_pile[-1] == key
        assert key not in played.discard_pile
        next_turn = step(played, EndTurn())
        assert key in next_turn.hand


def test_anger_encoder_has_attack_magnitude_and_rebound():
    for card in (ANGER, ANGER.upgraded()):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE and token.amount > 0
                   for token in tokens)
        assert any(token.kind == 26 for token in tokens)
