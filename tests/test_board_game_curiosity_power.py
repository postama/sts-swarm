from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Target,
                           Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import (CURIOSITY, POWERS,
                                                     UNCAPPED_STRENGTH)


def test_curiosity_stacks_uncapped_strength_only_for_power_cards():
    assert POWERS[CURIOSITY.key] is CURIOSITY
    grant = CardDefinition("grant_curiosity_fixture", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=CURIOSITY),
    ))
    skill = CardDefinition("curiosity_skill_fixture", 0, ())
    power_card = CardDefinition("curiosity_power_fixture", 0, (), power=True)
    state = new_game(deck=(), cards={card.key: card for card in
                                     (grant, skill, power_card)}, enemy_hp=100)
    state.hand = [grant.key, skill.key, power_card.key]
    state.enemy_strength = 7
    active = step(state, PlayCard(0))
    after_skill = step(active, PlayCard(0))
    assert after_skill.enemy_strength == 7
    after_power = step(after_skill, PlayCard(0))
    assert after_power.enemy_strength == 9
    assert after_power.enemy_power_stacks[UNCAPPED_STRENGTH.key] == 2
    tokens = mechanic_tokens(CURIOSITY)
    assert any(token.trigger == Trigger.POWER_CARD_PLAYED for token in tokens)
    assert any(token.kind == 123 for token in tokens)
    assert SemanticEntityEncoder()(CURIOSITY).shape == (64,)
