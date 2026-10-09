from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, CardKind, Effect, EffectType, Target


def test_explicit_card_kind_distinguishes_playable_status_from_skill():
    skill = CardDefinition("skill", 1, ())
    status = CardDefinition("status", 1, (), card_kind=CardKind.STATUS)
    curse = CardDefinition("curse", 1, (), card_kind=CardKind.CURSE)
    assert skill.is_skill and skill.kind == CardKind.SKILL
    assert not status.is_skill and status.kind == CardKind.STATUS
    assert not curse.is_skill and curse.kind == CardKind.CURSE
    assert [mechanic_tokens(card)[1].card_kind for card in (skill, status, curse)] == [
        CardKind.SKILL, CardKind.STATUS, CardKind.CURSE]
    assert SemanticEntityEncoder()([skill, status, curse]).shape == (3, 64)


def test_explicit_attack_kind_can_identify_attack_without_damage_effect():
    setup = CardDefinition("setup-attack", 1, (), card_kind=CardKind.ATTACK)
    damage = CardDefinition("damage-attack", 1, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    ))
    assert setup.is_attack and not setup.is_skill
    assert damage.is_attack and damage.kind == CardKind.ATTACK
