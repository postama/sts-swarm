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


def test_temporary_strength_does_not_reduce_uncapped_strength():
    uncapped = PotionDefinition("uncapped", (
        Effect(EffectType.GAIN_STRENGTH, 9, Target.SELF,
               ignore_strength_cap=True),))
    temporary = PotionDefinition("temp", (
        Effect(EffectType.GAIN_TEMP_STRENGTH, 1, Target.SELF),))
    state = new_game(potions=(uncapped, temporary), enemy_attack=0)
    raised = step(state, UsePotion(0))
    assert raised.player_strength == 9
    after = step(raised, UsePotion(0))
    assert (after.player_strength, after.temporary_strength) == (9, 0)


def test_doubling_strength_respects_cap_and_original_temporary_expiry():
    double = CardDefinition("double", 0, (Effect(EffectType.DOUBLE_STRENGTH, 0, Target.SELF),))
    state = new_game(deck=(double.key,), cards={double.key: double}, hand_size=1)
    state.player_strength = 2
    state.temporary_strength = 1
    doubled = step(state, PlayCard(0))
    assert (doubled.player_strength, doubled.temporary_strength) == (4, 1)
    expired = step(doubled, EndTurn())
    assert (expired.player_strength, expired.temporary_strength) == (3, 0)
    state.player_strength = 6
    assert step(state, PlayCard(0)).player_strength == 8
