from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PowerDefinition, Target, Trigger, TriggeredEffect,
                           new_game, step)


EXHAUST_ATTACK = CardDefinition("exhaust-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),), exhaust=True)
FILLER = CardDefinition("living-trigger-filler", 0, ())
POWER = PowerDefinition("living-exhaust-draw", (), (
    TriggeredEffect(Trigger.CARD_EXHAUST, 1.0, (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    ), requires_living_enemy=True),
))


def _state(enemy_hp: int):
    cards = {card.key: card for card in (EXHAUST_ATTACK, FILLER)}
    state = new_game(deck=(EXHAUST_ATTACK.key, FILLER.key), cards=cards,
                     hand_size=1, enemy_hp=enemy_hp, enemy_attack=0)
    state.hand = [EXHAUST_ATTACK.key]
    state.draw_pile = [FILLER.key]
    state.player_power_definitions[POWER.key] = POWER
    state.power_stacks[POWER.key] = 1
    return state


def test_exhaust_draw_needs_living_enemy_after_attack_resolves():
    survives = step(_state(2), PlayCard(0))
    assert FILLER.key in survives.hand
    defeated = step(_state(1), PlayCard(0))
    assert FILLER.key not in defeated.hand
    assert defeated.draw_pile == [FILLER.key]


def test_living_enemy_condition_is_encoded():
    assert any(token.kind == 28 for token in mechanic_tokens(POWER))
    assert SemanticEntityEncoder()(POWER).shape == (64,)
