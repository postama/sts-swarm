from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.actions import UsePotion
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, PotionDefinition, Target


def test_dexterity_modifies_each_card_block_effect_and_persists():
    buff = CardDefinition("buff", 0, (Effect(EffectType.GAIN_DEXTERITY, 2, Target.SELF),))
    defend = CardDefinition("defend", 0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ))
    cards = {card.key: card for card in (buff, defend)}
    state = new_game(deck=tuple(cards), cards=cards, hand_size=2, enemy_attack=0)
    state = step(state, PlayCard(state.hand.index(buff.key)))
    blocked = step(state, PlayCard(state.hand.index(defend.key)))
    assert (blocked.block, blocked.player_dexterity) == (6, 2)
    assert state.player_dexterity == 2
    assert step(blocked, EndTurn()).player_dexterity == 2


def test_dexterity_does_not_modify_potion_block_and_negative_block_floors_at_zero():
    defend = CardDefinition("defend", 0, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
    potion = PotionDefinition("block", (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),))
    state = new_game(deck=(defend.key,), cards={defend.key: defend}, hand_size=1,
                     potions=(potion,))
    state.player_dexterity = -2
    assert step(state, PlayCard(0)).block == 0
    assert step(state, UsePotion(0)).block == 2
