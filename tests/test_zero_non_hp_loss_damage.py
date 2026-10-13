from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           PowerDefinition, Target, new_game, step)


def test_zero_non_hp_loss_damage_power_suppresses_attacks_until_end_turn():
    power = PowerDefinition("zero_damage_fixture", (), max_stacks=1,
                            zero_non_hp_loss_damage=True,
                            expires_after_end_turn=True)
    grant = CardDefinition("grant_zero_damage", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=power),
    ))
    attack = CardDefinition("attack_fixture", 0, (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={grant.key: grant, attack.key: attack},
                     enemy_hp=10, enemy_attack=0)
    state.hand = [grant.key, attack.key]
    active = step(state, PlayCard(0))
    assert step(active, PlayCard(0)).enemy_hp == 10
    expired = step(active, EndTurn())
    assert power.key not in expired.power_stacks
    expired.hand = [attack.key]
    assert step(expired, PlayCard(0)).enemy_hp == 7
    assert any(token.kind == 122 for token in mechanic_tokens(power))
    assert SemanticEntityEncoder()(power).shape == (64,)
