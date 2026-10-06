from spire_rl.game import PlayCard, new_game, step
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_area_target_applies_to_the_current_single_enemy():
    card = CardDefinition("area", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_ENEMIES),
        Effect(EffectType.APPLY_WEAK, 1, Target.ALL_ENEMIES),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_weak) == (28, 1)
    assert any(token.target == int(Target.ALL_ENEMIES) for token in mechanic_tokens(card))
