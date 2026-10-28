from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Resource, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CARNAGE, FEEL_NO_PAIN
from spire_rl.game.content.board_game.cards.feel_no_pain import POWER


def test_feel_no_pain_stacks_block_on_exhaust():
    state = new_game(deck=(FEEL_NO_PAIN.key, FEEL_NO_PAIN.key, "BGWrithe"),
                     cards=CARDS, hand_size=3)
    state.hand = [FEEL_NO_PAIN.key, FEEL_NO_PAIN.key, "BGWrithe"]
    first = step(state, PlayCard(0))
    second = step(first, PlayCard(0))
    assert second.power_stacks[POWER.key] == 2
    after_exhaust = step(second, PlayCard(0))
    assert after_exhaust.block == 2
    assert after_exhaust.energy == 0


def test_feel_no_pain_upgrade_cost_and_encoder_timing():
    assert FEEL_NO_PAIN.cost == 1
    assert FEEL_NO_PAIN.upgraded().cost == 0
    for card in (FEEL_NO_PAIN, FEEL_NO_PAIN.upgraded()):
        tokens = mechanic_tokens(card)
        assert any(token.trigger == Trigger.CARD_EXHAUST for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_BLOCK for token in tokens)


def test_source_feel_no_pain_blocks_attack_after_ethereal_end_turn_exhaust():
    state = new_game(deck=(), cards=CARDS, enemy_attack=1)
    state.hand = [FEEL_NO_PAIN.key, CARNAGE.key]
    active = step(state, PlayCard(0))
    after_turn = step(active, EndTurn())
    assert CARNAGE.key in after_turn.exhaust_pile
    assert (after_turn.player_hp, after_turn.block) == (30, 0)
    assert active.power_stacks[POWER.key] == 1
    tokens = mechanic_tokens(POWER)
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.resource == Resource.PLAYER_BLOCK for token in tokens)
