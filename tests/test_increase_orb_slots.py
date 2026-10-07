from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.orbs import LIGHTNING


def test_more_slots_delay_overflow_evoke_and_preserve_orb_order():
    increase = CardDefinition("increase", 0, (
        Effect(EffectType.INCREASE_ORB_SLOTS, 1, Target.SELF),
        Effect(EffectType.CHANNEL_ORB, 2, Target.SELF, orb=LIGHTNING),
    ))
    state = new_game(deck=(increase.key,), cards={increase.key: increase}, hand_size=1,
                     orb_slots=1, enemy_attack=0)
    result = step(state, PlayCard(0))
    assert result.orb_slots == 2
    assert result.orbs == [LIGHTNING, LIGHTNING]
    assert result.enemy_hp == state.enemy_hp
    assert state.orb_slots == 1


def test_orb_slot_increase_is_numerical_encoder_input():
    one = CardDefinition("one", 0, (Effect(EffectType.INCREASE_ORB_SLOTS, 1, Target.SELF),))
    two = CardDefinition("two", 0, (Effect(EffectType.INCREASE_ORB_SLOTS, 2, Target.SELF),))
    assert mechanic_tokens(one)[-1].amount < mechanic_tokens(two)[-1].amount
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(two).shape == (16,)
