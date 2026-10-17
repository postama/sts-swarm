"""The Library; source: events/BGTheLibrary.java.

Read previews five normal reward draws and requires choosing one distinct
card. Sleep heals 3 HP. The source's Peace Pipe and Regal Pillow additions
are commented out, and skipping the Read choice is a source TODO.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGThe Library", (
    EventOptionDefinition("read", (
        Effect(EffectType.OFFER_NORMAL_CARD_CHOICE, 5, Target.SELF),
    )),
    EventOptionDefinition("sleep", (
        Effect(EffectType.HEAL, 3, Target.SELF),
    )),
))
