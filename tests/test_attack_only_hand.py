from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, legal_actions, new_game


CLASH_LIKE = CardDefinition("test-clash", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),), attack_only_hand=True)
OTHER_ATTACK = CardDefinition("other-attack", 1, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))
SKILL = CardDefinition("skill", 1, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))


def test_attack_only_hand_changes_legal_actions_with_hand_contents():
    cards = {card.key: card for card in (CLASH_LIKE, OTHER_ATTACK, SKILL)}
    ready = new_game(deck=(CLASH_LIKE.key, OTHER_ATTACK.key), cards=cards,
                     hand_size=2)
    assert PlayCard(ready.hand.index(CLASH_LIKE.key)) in legal_actions(ready)
    blocked = new_game(deck=(CLASH_LIKE.key, SKILL.key), cards=cards,
                       hand_size=2)
    assert PlayCard(blocked.hand.index(CLASH_LIKE.key)) not in legal_actions(blocked)


def test_attack_only_hand_is_encoded_as_a_distinct_constraint():
    assert any(token.kind == 27 for token in mechanic_tokens(CLASH_LIKE))
    assert not any(token.kind == 27 for token in mechanic_tokens(OTHER_ATTACK))
    assert SemanticEntityEncoder()(CLASH_LIKE).shape == (64,)
