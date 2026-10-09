"""Echo Form and upgrade; source: cards/BGBlue/BGEchoForm.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.echo_form import POWER as ECHO_FORM


_POWER = Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ECHO_FORM)

UPGRADED = CardDefinition("BGEchoForm+", 3, (_POWER,), power=True)
CARD = CardDefinition("BGEchoForm", 3, (_POWER,), power=True,
                      ethereal=True, upgrade=UPGRADED)
