from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EndTurn, PlayCard, Resource, Target, Trigger,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.powers import FREE_ATTACK, POWERS


GRANT = CardDefinition("grant-free-attack", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=FREE_ATTACK),
))
ATTACK = CardDefinition("expensive-attack", 2, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
), card_kind=CardKind.ATTACK)
SKILL = CardDefinition("expensive-skill", 2, (
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
), card_kind=CardKind.SKILL)
CARDS = {card.key: card for card in (GRANT, ATTACK, SKILL)}


def test_free_attack_power_caps_and_waives_only_attack_cost():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [GRANT.key]
    powered = step(state, PlayCard(0))
    assert powered.power_stacks[FREE_ATTACK.key] == 1
    powered.hand = [SKILL.key, ATTACK.key]
    powered.energy = 0
    assert PlayCard(0) not in legal_actions(powered)
    assert PlayCard(1) in legal_actions(powered)
    after = step(powered, PlayCard(1))
    assert after.enemy_hp == 8
    assert FREE_ATTACK.key not in after.power_stacks


def test_free_attack_power_expires_unspent_and_encodes_condition():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [GRANT.key]
    powered = step(state, PlayCard(0))
    assert FREE_ATTACK.key not in step(powered, EndTurn()).power_stacks
    assert POWERS[FREE_ATTACK.key] is FREE_ATTACK
    tokens = mechanic_tokens(FREE_ATTACK)
    assert any(token.effect_type == EffectType.GRANT_NEXT_ATTACK_FREE
               and token.resource == Resource.CARD_COST
               and token.card_kind == CardKind.ATTACK for token in tokens)
    assert any(token.trigger == Trigger.END_TURN for token in tokens)
