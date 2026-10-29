from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, Resource, Trigger, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_demon_form_grants_strength_on_future_turn_starts_and_caps():
    card = CardDefinition("demon", 0, (Effect(EffectType.GAIN_DEMON_FORM, 2, Target.SELF),), power=True)
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1, enemy_attack=0)
    played = step(state, PlayCard(0))
    assert (played.player_strength, played.player_demon_form) == (0, 2)
    later = step(played, EndTurn())
    assert later.player_strength == 2
    for _ in range(4):
        later = step(later, EndTurn())
    assert later.player_strength == 8


def test_demon_form_encoder_links_future_gain_to_strength():
    card = CardDefinition("demon", 0, (
        Effect(EffectType.GAIN_DEMON_FORM, 2, Target.SELF),
    ), power=True)
    assert any(token.effect_type == EffectType.GAIN_DEMON_FORM
               and token.resource == Resource.PLAYER_STRENGTH
               and token.target == Target.SELF
               for token in mechanic_tokens(card))
    assert any(token.kind == 305
               and token.effect_type == EffectType.GAIN_STRENGTH
               and token.trigger == Trigger.TURN_START
               and token.resource == Resource.PLAYER_STRENGTH
               for token in mechanic_tokens(card))
