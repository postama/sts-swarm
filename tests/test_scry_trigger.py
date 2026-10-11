from spire_rl.game import (CardDefinition, ChooseScryDiscards, Effect,
                           EffectType, PlayCard, PowerDefinition, Target,
                           Trigger, TriggeredEffect, new_game, step)


POWER = PowerDefinition("scry_trigger_test", (), (
    TriggeredEffect(Trigger.SCRY, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ), scale_with_power_stacks=True),
))
GRANT = CardDefinition("scry_trigger_grant_test", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),
), power=True)
SCRY = CardDefinition("scry_trigger_card_test", 0, (
    Effect(EffectType.SCRY, 2, Target.SELF),
))
FILLER = CardDefinition("scry_trigger_filler_test", 0, ())
CARDS = {card.key: card for card in (GRANT, SCRY, FILLER)}


def test_scry_trigger_fires_once_regardless_of_discard_count():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [GRANT.key, SCRY.key]
    state.draw_pile = [FILLER.key] * 2
    powered = step(state, PlayCard(0))
    pending = step(powered, PlayCard(0))
    assert pending.block == 2
    resolved = step(pending, ChooseScryDiscards((0, 1)))
    assert resolved.block == 2


def test_empty_draw_pile_does_not_start_scry_trigger():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [GRANT.key, SCRY.key]
    powered = step(state, PlayCard(0))
    played = step(powered, PlayCard(0))
    assert (played.block, played.pending_scry_cards) == (0, ())
