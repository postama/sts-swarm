"""Encounter reward table; source: monsters/MonsterGroupRewardsList.java.

The source dungeon uses gold and potion columns directly. Relic and upgrade
columns record the corresponding encounter reward intent; no source entry
currently sets upgrade.
"""

from ...definitions import EncounterRewardDefinition


_SOURCE_ROWS: tuple[tuple[str, int, bool, bool, bool], ...] = (
    ("BGCultist", 1, False, False, False),
    ("BoardGame:Jaw Worm (Easy)", 1, True, False, False),
    ("BoardGame:2 Louse", 1, False, False, False),
    ("BoardGame:Easy Small Slimes", 0, True, False, False),
    ("BoardGame:Cultist and SpikeSlime", 1, True, False, False),
    ("BoardGame:Cultist and Louse", 1, False, False, False),
    ("BoardGame:Fungi Beasts", 1, True, False, False),
    ("BoardGame:Slime Trio", 1, False, False, False),
    ("BoardGame:3 Louse (Hard)", 1, False, False, False),
    ("BoardGame:Large Slime", 1, True, False, False),
    ("BoardGame:Sneaky Gremlin Team", 1, True, False, False),
    ("BoardGame:Angry Gremlin Team", 2, False, False, False),
    ("BoardGame:Blue Slaver", 2, False, False, False),
    ("BoardGame:Red Slaver", 1, False, False, False),
    ("BoardGame:Looter", 0, True, False, False),
    ("BoardGame:Jaw Worm (Medium)", 1, False, False, False),
    ("BoardGame:A7 Looter and Acid Slime", 0, True, False, False),
    ("BoardGame:A7 Jaw Worm and Spike Slime", 1, False, False, False),
    ("BoardGame:Lagavulin", 2, False, True, False),
    ("BoardGame:Gremlin Nob", 2, False, True, False),
    ("BoardGame:3 Sentries", 2, False, True, False),
    ("The Guardian", 3, False, False, False),
    ("Hexaghost", 3, False, False, False),
    ("Slime Boss", 3, False, False, False),
    ("BoardGame:Centurion A", 1, False, False, False),
    ("BoardGame:Centurion B", 1, True, False, False),
    ("BoardGame:Looter (Hard)", 0, True, False, False),
    ("BoardGame:Another Looter (Hard)", 0, True, False, False),
    ("BoardGame:Chosen and Cultist", 1, True, False, False),
    ("BoardGame:Chosen and Byrd", 2, False, False, False),
    ("BoardGame:3 Cultists", 2, False, False, False),
    ("BoardGame:3 Byrds", 1, False, False, False),
    ("BoardGame:SphericGuardian", 1, False, False, False),
    ("BoardGame:SnakePlant", 1, False, False, False),
    ("BoardGame:Snecko", 1, False, False, False),
    ("BoardGame:Shelled Parasite", 0, True, False, False),
    ("BoardGame:A7 Shelled Parasite and Fungi Beast", 0, True, False, False),
    ("BoardGame:A7 Spheric Guardian and Sentry A", 1, False, False, False),
    ("BoardGame:Book of Stabbing", 2, False, True, False),
    ("BoardGame:Gremlin Leader", 2, False, True, False),
    ("BoardGame:Taskmaster", 2, False, True, False),
    ("Automaton", 3, False, False, False),
    ("Champ", 3, False, False, False),
    ("Collector", 3, False, False, False),
    ("BoardGame:Jaw Worms (Hard)", 2, False, False, False),
    ("BoardGame:Spire Growth", 1, True, False, False),
    ("BoardGame:Exploder and Friends", 1, False, False, False),
    ("BoardGame:Repulsor and Friends", 0, True, False, False),
    ("BoardGame:Orb Walker v2.3", 1, False, False, False),
    ("BoardGame:Orb Walker v3.2", 1, False, False, False),
    ("BoardGame:Transient", 2, False, False, False),
    ("BoardGame:Maw", 1, False, False, False),
    ("BoardGame:Writhing Mass", 0, True, False, False),
    ("BoardGame:3 Darklings", 0, True, False, False),
    ("BoardGame:Giant Head", 3, False, True, False),
    ("BoardGame:Nemesis", 3, False, True, False),
    ("BoardGame:Reptomancer", 3, False, True, False),
    ("BoardGame:A7 Exploder and Friends", 1, False, False, False),
    ("BoardGame:A7 Repulsor and Friends", 0, True, False, False),
    ("BoardGame:Shield and Spear", 0, False, True, False),
    ("Time Eater", 0, False, False, False),
    ("Awakened One", 0, False, False, False),
    ("Donu and Deca", 0, False, False, False),
    ("The Heart", 0, False, False, False),
)


ENCOUNTER_REWARDS: dict[str, EncounterRewardDefinition] = {
    reward.key: reward for reward in
    (EncounterRewardDefinition(*row) for row in _SOURCE_ROWS)
}

if len(ENCOUNTER_REWARDS) != len(_SOURCE_ROWS):
    raise ValueError("duplicate encounter reward keys")
