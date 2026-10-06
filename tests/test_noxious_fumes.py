from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_noxious_fumes_applies_poison_after_future_turn_draw():
    card = CardDefinition("fumes", 0, (Effect(EffectType.GAIN_NOXIOUS_FUMES, 1, Target.ENEMY),),
                          power=True)
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1, enemy_attack=0)
    played = step(state, PlayCard(0))
    assert (played.enemy_poison, played.noxious_fumes_single) == (0, 1)
    later = step(played, EndTurn())
    assert (later.enemy_hp, later.enemy_poison) == (30, 1)
    again = step(later, EndTurn())
    assert (again.enemy_hp, again.enemy_poison) == (29, 2)
