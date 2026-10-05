from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


def test_victory_effect_heals_after_lethal_card_once():
    card = CardDefinition("finish", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),))
    relic = RelicDefinition("heal-on-win", (
        TriggeredEffect(Trigger.VICTORY, 1.0,
                        (Effect(EffectType.HEAL, 1, Target.SELF),)),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card},
                     relics=(relic,), enemy_hp=2, player_hp=3, player_max_hp=5,
                     hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_hp, result.winner) == (0, 4, "player")
    assert state.player_hp == 3


def test_victory_effect_does_not_revive_a_player_at_zero_hp():
    card = CardDefinition("last-attack", 0, (
        Effect(EffectType.LOSE_HP, 1, Target.SELF),
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    ))
    relic = RelicDefinition("heal-on-win", (
        TriggeredEffect(Trigger.VICTORY, 1.0,
                        (Effect(EffectType.HEAL, 1, Target.SELF),)),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card}, relics=(relic,),
                     enemy_hp=1, player_hp=1, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.player_hp == 0
