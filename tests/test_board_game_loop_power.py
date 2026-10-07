from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Target, Trigger, legal_actions, new_game, step)
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING
from spire_rl.game.content.board_game.powers import LOOP, POWERS


def test_loop_power_creates_independent_end_turn_instances():
    assert POWERS[LOOP.key] is LOOP
    apply_one = CardDefinition("apply_one", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=LOOP),))
    apply_two = CardDefinition("apply_two", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=LOOP),))
    cards = {card.key: card for card in (apply_one, apply_two)}
    state = new_game(deck=(apply_one.key,), cards=cards, hand_size=1,
                     enemy_attack=3)
    state.orbs = [LIGHTNING, FROST]
    first = step(state, PlayCard(0))
    first.hand = [apply_two.key]
    second = step(first, PlayCard(0))
    assert second.power_stacks == {LOOP.key: 3}
    assert second.orb_loops == [1, 2]
    assert len(legal_actions(second)) == 4
    result = step(second, EndTurn((0, 1)))
    assert result.enemy_hp == state.enemy_hp - 2
    assert result.player_hp == state.player_hp


def test_loop_power_encodes_end_turn_orb_trigger():
    tokens = mechanic_tokens(LOOP)
    assert any(token.effect_type == EffectType.GAIN_ORB_LOOP
               and token.trigger == Trigger.END_TURN for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(LOOP).shape == (16,)
