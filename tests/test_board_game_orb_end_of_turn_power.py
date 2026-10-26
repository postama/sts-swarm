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


def test_orb_end_of_turn_power_allows_negative_stacks_and_clamps_both_bounds():
    state = new_game(deck=(), enemy_attack=0)

    def apply(current, amount):
        card = CardDefinition("apply", 0, (
            Effect(EffectType.APPLY_POWER, amount, Target.SELF,
                   power=ORB_END_OF_TURN),))
        current.cards[card.key] = card
        current.hand = [card.key]
        return step(current, PlayCard(0))

    high = apply(state, 1000)
    assert high.power_stacks[ORB_END_OF_TURN.key] == 999
    assert high.orb_passive_bonus == 999

    low = apply(high, -2000)
    assert low.power_stacks[ORB_END_OF_TURN.key] == -999
    assert low.orb_passive_bonus == -999

    low.orbs = [FROST]
    low.enemy_attack = 2
    after = step(low, EndTurn())
    assert after.player_hp == low.player_hp - 2  # Frost's Block bottoms out at zero.

    cleared = apply(low, 999)
    assert ORB_END_OF_TURN.key not in cleared.power_stacks
    assert cleared.orb_passive_bonus == 0

    tokens = mechanic_tokens(ORB_END_OF_TURN)
    assert any(token.kind == 29 for token in tokens)
    assert any(token.kind == 302 and token.amount < 0 for token in tokens)
