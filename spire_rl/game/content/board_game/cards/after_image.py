"""After Image; source: cards/BGGreen/BGAfterImage.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.after_image import POWER as AFTER_IMAGE


UPGRADED = CardDefinition("BGAfterImage+", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=AFTER_IMAGE),
), power=True, card_kind=CardKind.POWER)

CARD = CardDefinition("BGAfterImage", 1, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=AFTER_IMAGE),
), upgrade=UPGRADED, power=True, card_kind=CardKind.POWER)
