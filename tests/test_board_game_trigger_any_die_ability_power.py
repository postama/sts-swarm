from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CopyDieAbility, DeclineDieCopy,
                           Effect, EffectType, PlayCard, PotionDefinition,
                           RelicDefinition, Resource, Target, Trigger,
                           UsePotion, legal_actions, new_game, step)
from spire_rl.game.content.board_game.powers import (POWERS,
                                                      TRIGGER_ANY_DIE_ABILITY)


COPYABLE = RelicDefinition("copyable", (), die_ability_effects=(
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
))
APPLY = PotionDefinition("apply-wildcard", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF,
           power=TRIGGER_ANY_DIE_ABILITY),
))


def test_wildcard_power_copies_ability_or_falls_back_to_block():
    state = new_game(deck=(), relics=(COPYABLE,), potions=(APPLY,), enemy_attack=0)
    pending = step(state, UsePotion(0))
    assert pending.die_copy_any == 1
    assert pending.power_stacks[TRIGGER_ANY_DIE_ABILITY.key] == 1
    copied = step(pending, CopyDieAbility(0))
    declined = step(pending, DeclineDieCopy())
    assert copied.block == 3
    assert declined.block == 1
    for result in (copied, declined):
        assert result.die_copy_any == 0
        assert TRIGGER_ANY_DIE_ABILITY.key not in result.power_stacks


def test_wildcard_power_encoder_marks_copy_and_fallback():
    assert POWERS[TRIGGER_ANY_DIE_ABILITY.key] is TRIGGER_ANY_DIE_ABILITY
    tokens = mechanic_tokens(TRIGGER_ANY_DIE_ABILITY)
    assert any(t.effect_type == EffectType.GRANT_DIE_COPY_ANY
               and t.resource == Resource.DIE_ABILITY for t in tokens)
    assert any(t.trigger == Trigger.DIE_COPY_USED for t in tokens)
    assert any(t.trigger == Trigger.DIE_COPY_DECLINED for t in tokens)
    assert any(t.effect_type == EffectType.GAIN_BLOCK for t in tokens)


def test_wildcard_decline_applies_default_block_before_manual_card_play():
    card = CardDefinition("wildcard-followup", 0, ())
    state = new_game(deck=(), cards={card.key: card},
                     potions=(APPLY,), enemy_attack=0)
    state.hand = [card.key]
    pending = step(state, UsePotion(0))
    assert PlayCard(0) in legal_actions(pending)
    direct = step(pending, PlayCard(0))
    assert direct.block == 1
    assert direct.die_copy_any == 0
    assert TRIGGER_ANY_DIE_ABILITY.key not in direct.power_stacks
    declined = step(pending, DeclineDieCopy())
    assert declined.block == 1
    assert PlayCard(0) in legal_actions(declined)
    assert step(declined, PlayCard(0)).block == direct.block
