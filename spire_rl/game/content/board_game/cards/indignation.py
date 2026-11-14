"""Indignation; source: cards/BGPurple/BGIndignation.java and actions/BGIndignationAction.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Stance, Target


def _effects(target: Target) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.APPLY_VULNERABLE, 1, target,
               requires_stance=Stance.WRATH),
        Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
               stance=Stance.WRATH, excludes_stance=Stance.WRATH),
    )


UPGRADED = CardDefinition("BGIndignation+", 1, _effects(Target.CHOSEN_ENEMY_ROW),
                          card_kind=CardKind.SKILL)
CARD = CardDefinition("BGIndignation", 1, _effects(Target.CHOSEN_ENEMY),
                      upgrade=UPGRADED, card_kind=CardKind.SKILL)
