"""Card-play reactions wait until every effect after a Scry choice resolves."""

from spire_rl.game import (CardDefinition, CardKind, ChooseScryDiscards,
                           Effect, EffectType, EnemyDefinition, PlayCard,
                           PowerDefinition, RelicDefinition, Target, Trigger,
                           TriggeredEffect, new_game, step)


ANGER = PowerDefinition("test-scry-anger", (), (
    TriggeredEffect(Trigger.SKILL_CARD_PLAYED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
    )),
))
ON_CARD = RelicDefinition("test-scry-card-play", (
    TriggeredEffect(Trigger.CARD_PLAYED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    )),
))
SKILL = CardDefinition("test-scry-then-block", 0, (
    Effect(EffectType.SCRY, 1, Target.SELF),
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
), card_kind=CardKind.SKILL)
FILLER = CardDefinition("test-scry-filler", 0, (), card_kind=CardKind.SKILL)


def test_skill_and_card_play_triggers_wait_for_scry_continuation():
    enemy = EnemyDefinition("test-scry-enemy", 10, 0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=ANGER),
    ))
    cards = {card.key: card for card in (SKILL, FILLER)}
    state = new_game(deck=(), cards=cards, enemy=enemy, relics=(ON_CARD,))
    state.hand = [SKILL.key]
    state.draw_pile = [FILLER.key]
    pending = step(state, PlayCard(0))
    assert pending.pending_scry_cards == (FILLER.key,)
    assert (pending.player_hp, pending.block) == (state.player_hp, 0)
    assert pending.pending_card_play_triggers is not None
    finished = step(pending, ChooseScryDiscards(()))
    assert (finished.player_hp, finished.block) == (state.player_hp, 1)
    assert finished.pending_card_play_triggers is None
