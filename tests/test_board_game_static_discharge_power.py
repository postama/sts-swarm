from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Target, new_game, step
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING
from spire_rl.game.content.board_game.powers import POWERS, STATIC_DISCHARGE


def test_static_discharge_power_stacks_only_lightning_passives():
    assert POWERS[STATIC_DISCHARGE.key] is STATIC_DISCHARGE
    apply = CardDefinition("apply", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=STATIC_DISCHARGE),))
    state = new_game(deck=(apply.key,), cards={apply.key: apply}, hand_size=1,
                     enemy_attack=2)
    state.orbs = [LIGHTNING, FROST]
    boosted = step(state, PlayCard(0))
    assert boosted.power_stacks[STATIC_DISCHARGE.key] == 2
    assert boosted.orb_type_passive_bonuses == {LIGHTNING.key: 2}
    after = step(boosted, EndTurn())
    assert after.enemy_hp == state.enemy_hp - 3
    assert after.player_hp == state.player_hp - 1


def test_static_discharge_power_encodes_orb_type():
    tokens = mechanic_tokens(STATIC_DISCHARGE)
    assert any(token.effect_type == EffectType.GAIN_ORB_TYPE_PASSIVE_BONUS for token in tokens)
    assert any(token.entity_type == 5 for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(STATIC_DISCHARGE).shape == (16,)
