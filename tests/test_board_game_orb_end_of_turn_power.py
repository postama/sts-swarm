from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.powers import ORB_END_OF_TURN, POWERS
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


def test_orb_end_of_turn_power_stacks_and_modifies_orb_passives():
    assert POWERS[ORB_END_OF_TURN.key] is ORB_END_OF_TURN
    apply = CardDefinition("apply", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=ORB_END_OF_TURN),))
    state = new_game(deck=(apply.key,), cards={apply.key: apply}, hand_size=1,
                     enemy_attack=4)
    state.orbs = [LIGHTNING, FROST]
    boosted = step(state, PlayCard(0))
    assert boosted.power_stacks[ORB_END_OF_TURN.key] == 2
    assert boosted.orb_passive_bonus == 2
    after = step(boosted, EndTurn())
    assert after.enemy_hp == state.enemy_hp - 3
    assert after.player_hp == state.player_hp - 1


def test_orb_end_of_turn_power_is_encoded_without_its_key():
    tokens = mechanic_tokens(ORB_END_OF_TURN)
    assert tokens[1].entity_type == 6
    assert any(token.effect_type == EffectType.GAIN_ORB_PASSIVE_BONUS for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(ORB_END_OF_TURN).shape == (16,)
