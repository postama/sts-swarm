"""Mind Bloom; source: events/BGMindBloom.java.

War fights one randomly selected Act 1 boss for a relic reward. Awake upgrades
two chosen cards at a cost of three HP; Rich grants five Gold; Healthy heals
to maximum HP before drawing a random Curse.
"""

from ....definitions import (Effect, EffectType, EncounterRewardDefinition,
                             EventDefinition, EventOptionDefinition, Target)
from ..encounters import HEXAGHOST, SLIME_BOSS, THE_GUARDIAN


_WAR_REWARD = EncounterRewardDefinition("Mind Bloom Boss Battle", relic=True)

EVENT = EventDefinition("BGMindBloom", (
    EventOptionDefinition("war", encounter_pool=(THE_GUARDIAN, HEXAGHOST,
                                                  SLIME_BOSS),
                          combat_reward=_WAR_REWARD),
    EventOptionDefinition("awake", (
        Effect(EffectType.LOSE_HP, 3, Target.SELF),
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 2, Target.SELF),
    ), min_upgradable_cards=2),
    EventOptionDefinition("rich", (
        Effect(EffectType.GAIN_GOLD, 5, Target.SELF),
    )),
    EventOptionDefinition("healthy", (
        Effect(EffectType.HEAL_TO_MAX_HP, 0, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_CURSES, 1, Target.SELF),
    )),
))
