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


def test_zero_damage_power_suppresses_card_self_damage_but_not_hp_loss():
    power = PowerDefinition("zero_self_damage_fixture", (), max_stacks=1,
                            zero_non_hp_loss_damage=True)
    grant = CardDefinition("grant_zero_self_damage", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=power),
    ))
    self_damage = CardDefinition("self_damage_fixture", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
        Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
    ))
    hp_loss = CardDefinition("hp_loss_fixture", 0, (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
    ))
    state = new_game(deck=(), cards={card.key: card for card in
                                     (grant, self_damage, hp_loss)}, enemy_attack=0)
    state.hand = [grant.key, self_damage.key, hp_loss.key]
    active = step(state, PlayCard(0))
    suppressed = step(active, PlayCard(0))
    assert (suppressed.player_hp, suppressed.enemy_hp) == (30, 30)
    assert step(step(active, PlayCard(0)), PlayCard(0)).player_hp == 28
