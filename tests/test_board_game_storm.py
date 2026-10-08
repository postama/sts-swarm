from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STORM
from spire_rl.game.content.board_game.orbs import LIGHTNING
from spire_rl.game.content.board_game.powers import STORM as STORM_POWER


def test_storm_card_applies_stacks_and_channels_next_turn():
    for card, stacks in ((STORM, 1), (STORM.upgraded(), 2)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                         enemy_attack=0)
        state.orb_slots = 3
        played = step(state, PlayCard(0))
        assert played.power_stacks[STORM_POWER.key] == stacks
        assert played.active_powers == [card.key]
        assert played.orbs == []
        result = step(played, EndTurn())
        assert result.orbs == [LIGHTNING] * stacks


def test_storm_encoder_links_power_and_post_draw_timing():
    for card in (STORM, STORM.upgraded()):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(t.effect_type == EffectType.APPLY_POWER for t in tokens)
        assert any(t.trigger == Trigger.TURN_START_AFTER_DRAW for t in tokens)
        assert any(t.effect_type == EffectType.CHANNEL_ORB for t in tokens)
