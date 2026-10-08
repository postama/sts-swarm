from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import APPARITION, CARDS
from spire_rl.game.content.board_game.powers import INVINCIBLE_PLAYER


def test_apparition_caps_total_hp_loss_and_exhausts():
    state = new_game(deck=(APPARITION.key,), cards=CARDS, hand_size=1,
                     enemy_attack=4)
    state.player_hp = 10
    played = step(state, PlayCard(0))
    assert played.energy == state.energy - 1
    assert played.exhaust_pile == [APPARITION.key]
    assert played.power_stacks[INVINCIBLE_PLAYER.key] == 1
    assert played.player_hp_loss_cap_remaining == 1
    ended = step(played, EndTurn())
    assert ended.player_hp == 9
    assert ended.player_hp_loss_cap_remaining is None


def test_apparition_upgrade_keeps_card_in_hand_at_turn_end():
    for card, ethereal in ((APPARITION, True), (APPARITION.upgraded(), False)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=0)
        ended = step(state, EndTurn())
        assert (card.key in ended.exhaust_pile) is ethereal
        assert card.key in CARDS
        assert card.exhaust
        assert card.ethereal is ethereal


def test_apparition_encoder_links_card_to_power():
    for card in (APPARITION, APPARITION.upgraded()):
        tokens = mechanic_tokens(card)
        assert any(t.effect_type == EffectType.APPLY_POWER for t in tokens)
        assert any(t.effect_type == EffectType.SET_HP_LOSS_CAP for t in tokens)
        assert any(t.effect_type == EffectType.CLEAR_HP_LOSS_CAP for t in tokens)
