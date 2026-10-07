"""Multi Cast and upgrade; source: cards/BGBlue/BGMultiCast.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGMultiCast+", -1, (
    Effect(EffectType.EVOKE_ORB, 1, Target.CHOSEN_ORB, x_amount_per_energy=1),
))
CARD = CardDefinition("BGMultiCast", -1, (
    Effect(EffectType.EVOKE_ORB, 0, Target.CHOSEN_ORB, x_amount_per_energy=1),
), upgrade=UPGRADED)
