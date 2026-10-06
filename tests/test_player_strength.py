from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.actions import UsePotion
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, PotionDefinition, Target


def test_strength_adds_damage_per_hit_and_caps_at_eight():
    buff = CardDefinition("buff", 0, (Effect(EffectType.GAIN_STRENGTH, 9, Target.SELF),))
    attack = CardDefinition("attack", 0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    ))
    state = new_game(deck=(buff.key, attack.key), cards={buff.key: buff, attack.key: attack},
                     hand_size=2, enemy_hp=30)
    state = step(state, PlayCard(state.hand.index(buff.key)))
    assert state.player_strength == 8
    state = step(state, PlayCard(state.hand.index(attack.key)))
    assert state.enemy_hp == 12


def test_temporary_strength_expires_at_end_of_turn():
    potion = PotionDefinition("temp", (Effect(EffectType.GAIN_TEMP_STRENGTH, 2, Target.SELF),))
    state = new_game(potions=(potion,))
    state.player_strength = 7
    boosted = step(state, UsePotion(0))
    assert (boosted.player_strength, boosted.temporary_strength) == (8, 1)
    next_turn = step(boosted, EndTurn())
    assert (next_turn.player_strength, next_turn.temporary_strength) == (7, 0)
