from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CopyDieAbility, DeclineTwoDieCopy,
                           Effect, EffectType, PlayCard, PotionDefinition,
                           RelicDefinition, Resource, Target, Trigger,
                           UsePotion, legal_actions, new_game, step)
from spire_rl.game.content.board_game.powers import (POWERS,
                                                      TRIGGER_TWO_DIE_ABILITY)


TWO_ABILITY = RelicDefinition("two-ability", (), die_ability_effects=(
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
), die_two_compatible=True)
OTHER_ABILITY = RelicDefinition("other-ability", (), die_ability_effects=(
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
))
APPLY = PotionDefinition("apply-two-copy", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF,
           power=TRIGGER_TWO_DIE_ABILITY),
))


def test_two_die_power_copies_only_compatible_relic_or_draws_one():
    filler = CardDefinition("filler", 0, ())
    state = new_game(deck=(), cards={filler.key: filler},
                     relics=(TWO_ABILITY, OTHER_ABILITY),
                     potions=(APPLY,), enemy_attack=0)
    state.draw_pile = [filler.key]
    pending = step(state, UsePotion(0))
    assert legal_actions(pending) == (CopyDieAbility(0), DeclineTwoDieCopy())
    copied = step(pending, CopyDieAbility(0))
    declined = step(pending, DeclineTwoDieCopy())
    assert copied.block == 2
    assert copied.hand == []
    assert declined.block == 0
    assert declined.hand == [filler.key]
    for result in (copied, declined):
        assert result.die_copy_two == 0
        assert TRIGGER_TWO_DIE_ABILITY.key not in result.power_stacks


def test_two_die_power_encoder_preserves_restriction_and_fallback():
    assert POWERS[TRIGGER_TWO_DIE_ABILITY.key] is TRIGGER_TWO_DIE_ABILITY
    tokens = mechanic_tokens(TRIGGER_TWO_DIE_ABILITY)
    assert any(t.effect_type == EffectType.GRANT_DIE_COPY_TWO
               and t.resource == Resource.DIE_ABILITY for t in tokens)
    assert any(t.trigger == Trigger.DIE_COPY_TWO_DECLINED for t in tokens)
    assert any(t.effect_type == EffectType.DRAW_CARDS for t in tokens)


def test_two_die_decline_draws_before_manual_card_play():
    card = CardDefinition("two-window-followup", 0, ())
    drawn = CardDefinition("two-window-drawn", 0, ())
    state = new_game(deck=(), cards={c.key: c for c in (card, drawn)},
                     potions=(APPLY,), enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [drawn.key]
    pending = step(state, UsePotion(0))
    assert PlayCard(0) in legal_actions(pending)
    assert PlayCard(1) not in legal_actions(pending)
    direct = step(pending, PlayCard(0))
    assert direct.hand == [drawn.key]
    assert direct.die_copy_two == 0
    assert TRIGGER_TWO_DIE_ABILITY.key not in direct.power_stacks
    declined = step(pending, DeclineTwoDieCopy())
    assert declined.hand == [card.key, drawn.key]
    assert PlayCard(0) in legal_actions(declined)
    assert step(declined, PlayCard(0)).hand == direct.hand
