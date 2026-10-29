from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, DiscardCards, Effect, EffectType, EndTurn,
                           PlayCard, PotionDefinition, Target, Trigger, UsePotion,
                           new_game, step)
from spire_rl.game.content.board_game.powers import AFTER_IMAGE, POWERS


DISCARD_TWO = CardDefinition("after-image-discard-two", 0, (
    Effect(EffectType.DISCARD_CHOSEN_HAND, 2, Target.SELF),
))
FILLER = CardDefinition("after-image-filler", 0, ())
CARDS = {card.key: card for card in (DISCARD_TWO, FILLER)}


def test_after_image_gains_block_once_for_two_card_discard():
    apply = PotionDefinition("apply-after-image", (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=AFTER_IMAGE),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(apply,), enemy_attack=0)
    state.hand = [DISCARD_TWO.key, FILLER.key, FILLER.key]
    pending = step(step(state, UsePotion(0)), PlayCard(0))
    after = step(pending, DiscardCards((0, 1)))
    assert (after.block, after.power_stacks[AFTER_IMAGE.key]) == (2, 2)


def test_after_image_ignores_automatic_end_turn_discard():
    apply = PotionDefinition("apply-after-image-at-end-turn", (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=AFTER_IMAGE),
    ))
    state = new_game(deck=(FILLER.key,) * 7, cards=CARDS, potions=(apply,),
                     enemy_attack=0, hand_size=2)
    powered = step(state, UsePotion(0))
    ended = step(powered, EndTurn())
    assert ended.block == 0
    assert ended.discard_pile.count(FILLER.key) == 2
    assert ended.power_stacks[AFTER_IMAGE.key] == 2


def test_after_image_is_registered_and_encodes_trigger():
    assert POWERS[AFTER_IMAGE.key] is AFTER_IMAGE
    tokens = mechanic_tokens(AFTER_IMAGE)
    assert any(token.trigger == Trigger.DISCARD_ACTION for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK for token in tokens)
