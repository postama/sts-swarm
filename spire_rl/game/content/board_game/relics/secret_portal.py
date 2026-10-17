"""Secret Portal; source: relics/BGSecretPortalRelic.java and BGWingBoots.java.

Its event grants a one-use map marker. The Wing Boots map patch consumes it
on the next upward move, even when that move follows a normal path.
"""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition(
    "BGSecretPortalRelic", (),
    passive_effects=(Effect(EffectType.TELEPORT_TO_HIGHER_MAP_ROOM, 1,
                            Target.SELF),),
    usable_as_payment=True,
    price=9999,
)
