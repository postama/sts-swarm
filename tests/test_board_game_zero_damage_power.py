from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Target, new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, ZERO_DAMAGE


def test_zero_damage_power_stops_damage_but_not_hp_loss():
    assert POWERS[ZERO_DAMAGE.key] is ZERO_DAMAGE
    grant = CardDefinition("grant_source_zero_damage", 0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ZERO_DAMAGE),
    ))
    attack = CardDefinition("source_zero_damage_attack", 0, (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
    ))
    lose_hp = CardDefinition("source_zero_damage_hp_loss", 0, (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
    ))
    cards = {card.key: card for card in (grant, attack, lose_hp)}
    state = new_game(deck=(), cards=cards, enemy_hp=10, enemy_attack=0)
    state.hand = [grant.key, attack.key, lose_hp.key]
    active = step(state, PlayCard(0))
    blocked = step(active, PlayCard(0))
    assert (blocked.enemy_hp, blocked.player_hp) == (10, 30)
    lost = step(blocked, PlayCard(0))
    assert (lost.enemy_hp, lost.player_hp) == (10, 28)
    assert ZERO_DAMAGE.key not in step(lost, EndTurn()).power_stacks
    assert any(token.kind == 122 for token in mechanic_tokens(ZERO_DAMAGE))
