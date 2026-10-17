"""Secret Portal; source: events/BGSecretPortal.java.

The pinned event presents only Take Portal; its Leave branch is commented out.
Taking it grants the BGSecretPortalRelic one-use map marker.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)
from ..relics.secret_portal import RELIC as SECRET_PORTAL


EVENT = EventDefinition("BGSecretPortal", (
    EventOptionDefinition("take_portal", (
        Effect(EffectType.GAIN_SPECIFIC_RELIC, 1, Target.SELF,
               relic=SECRET_PORTAL),
    )),
))
