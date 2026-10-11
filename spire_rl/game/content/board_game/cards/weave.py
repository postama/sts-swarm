"""Weave and upgrade; source: cards/BGPurple/BGWeave.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _weave(key: str, damage: int, scry_bonus: int) -> CardDefinition:
    return CardDefinition(
        key, 0, (Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),),
        on_scry_discard_effects=(
            Effect(EffectType.PLAY_SCRIED_CARD, scry_bonus, Target.ENEMY),))


UPGRADED = _weave("BGWeave+", 2, 6)
CARD = CardDefinition(
    "BGWeave", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
    upgrade=UPGRADED,
    on_scry_discard_effects=(Effect(EffectType.PLAY_SCRIED_CARD, 5, Target.ENEMY),))
